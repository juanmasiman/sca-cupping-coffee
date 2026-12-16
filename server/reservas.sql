-- LENTO! carrito — reservas
--
-- Run in the Supabase SQL editor. Safe to run again: it creates what is
-- missing and replaces functions and policies with identical ones.
--
-- How it works
--   1. The quote on lento.cafe calls solicitar_reserva(): a request lands
--      here with estado 'solicitud'. The public never reads this table.
--   2. The owner opens lento.cafe/admin/, sees the request, and when the
--      deposit arrives marks it 'apartada'. A trigger refuses it if it
--      overlaps another apartada/confirmada event (with buffers).
--   3. The public calendar calls horarios_ocupados(): it gets only time
--      ranges (date, from, to) of apartada/confirmada events and manual
--      blocks, already widened by the buffers. No names, no places.
--
-- Buffers around an event: 1 h travel + 1 h setup before, 1 h teardown +
-- 1 h travel after. Several events per day are fine if they don't touch.

-- ------------------------------------------------------------
-- Who may use the admin panel

create table if not exists public.admins_lento (
  email text primary key
);
alter table public.admins_lento enable row level security;
-- No policies: only security-definer functions read it.

insert into public.admins_lento (email) values ('jm@lento.cafe')
  on conflict do nothing;

create or replace function public.es_admin_lento()
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce(
    (auth.jwt() ->> 'email') is not null
    and lower(auth.jwt() ->> 'email') in (select lower(email) from public.admins_lento),
    false);
$$;
revoke all on function public.es_admin_lento() from public;
grant execute on function public.es_admin_lento() to anon, authenticated;

-- ------------------------------------------------------------
-- Reservations

create table if not exists public.reservas (
  id uuid primary key default gen_random_uuid(),
  creada timestamptz not null default now(),
  actualizada timestamptz not null default now(),
  codigo text not null unique,
  estado text not null default 'solicitud'
    check (estado in ('solicitud','apartada','confirmada','realizada','cancelada')),
  fecha date not null,
  hora_inicio time not null,
  horas numeric(4,1) not null check (horas between 1 and 12),
  invitados int not null check (invitados between 1 and 5000),
  paquete text,
  tipo_evento text,
  departamento text,
  lugar text,
  nombre text,
  telefono text,
  correo text,
  total numeric(10,2),
  anticipo numeric(10,2),
  anticipo_recibido date,
  notas_cliente text,
  notas_internas text,
  cotizacion jsonb
);
create index if not exists reservas_fecha on public.reservas (fecha);
create index if not exists reservas_estado on public.reservas (estado);

alter table public.reservas enable row level security;

drop policy if exists "admin lee reservas" on public.reservas;
create policy "admin lee reservas" on public.reservas
  for select using (public.es_admin_lento());
drop policy if exists "admin edita reservas" on public.reservas;
create policy "admin edita reservas" on public.reservas
  for update using (public.es_admin_lento()) with check (public.es_admin_lento());
drop policy if exists "admin crea reservas" on public.reservas;
create policy "admin crea reservas" on public.reservas
  for insert with check (public.es_admin_lento());
drop policy if exists "admin borra reservas" on public.reservas;
create policy "admin borra reservas" on public.reservas
  for delete using (public.es_admin_lento());

-- Manual blocks: days or hours the cart is not available (maintenance, a
-- private event, vacation). desde/hasta null = the whole day.
create table if not exists public.bloqueos (
  id uuid primary key default gen_random_uuid(),
  fecha date not null,
  desde time,
  hasta time,
  motivo text
);
alter table public.bloqueos enable row level security;
drop policy if exists "admin bloqueos" on public.bloqueos;
create policy "admin bloqueos" on public.bloqueos
  for all using (public.es_admin_lento()) with check (public.es_admin_lento());

-- ------------------------------------------------------------
-- Overlap check when an event is held (apartada/confirmada)

create or replace function public.reservas_rango(f date, h time, horas numeric)
returns tstzrange
language sql immutable
as $$
  select tstzrange(
    ((f + h) - interval '2 hours') at time zone 'America/El_Salvador',
    ((f + h) + make_interval(mins => (horas * 60)::int) + interval '2 hours') at time zone 'America/El_Salvador',
    '[)');
$$;

create or replace function public.reservas_antes_de_guardar()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare choque text;
begin
  new.actualizada := now();
  if new.estado in ('apartada','confirmada') then
    select r.codigo into choque
      from public.reservas r
     where r.id <> new.id
       and r.estado in ('apartada','confirmada')
       and public.reservas_rango(r.fecha, r.hora_inicio, r.horas)
           && public.reservas_rango(new.fecha, new.hora_inicio, new.horas)
     limit 1;
    if choque is not null then
      raise exception 'Choca con la reserva % (con montaje y traslado).', choque
        using errcode = 'P0001';
    end if;
    if new.anticipo_recibido is null then new.anticipo_recibido := current_date; end if;
  end if;
  return new;
end;
$$;

drop trigger if exists reservas_antes on public.reservas;
create trigger reservas_antes before insert or update on public.reservas
  for each row execute function public.reservas_antes_de_guardar();

-- ------------------------------------------------------------
-- Public: request a reservation from the quote

create or replace function public.solicitar_reserva(p jsonb)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_fecha date := (p ->> 'fecha')::date;
  v_hora time := (p ->> 'hora_inicio')::time;
  v_horas numeric := (p ->> 'horas')::numeric;
  v_inv int := (p ->> 'invitados')::int;
  v_tel text := left(coalesce(p ->> 'telefono',''), 40);
  v_codigo text := p ->> 'codigo';
  hoy date := (now() at time zone 'America/El_Salvador')::date;
begin
  if v_fecha is null or v_hora is null or v_horas is null or v_inv is null then
    raise exception 'Faltan datos de la cotización.' using errcode = 'P0001';
  end if;
  if v_fecha < hoy + 3 or v_fecha > hoy + 400 then
    raise exception 'Fecha fuera de rango.' using errcode = 'P0001';
  end if;
  if v_hora < time '07:00' or v_hora + make_interval(mins => (v_horas*60)::int) > time '22:00'
     or v_horas < 1 or v_horas > 12 then
    raise exception 'Horario fuera de rango.' using errcode = 'P0001';
  end if;
  if v_inv < 10 or v_inv > 200 then
    raise exception 'Cantidad de personas fuera de rango.' using errcode = 'P0001';
  end if;
  if length(regexp_replace(v_tel, '\D', '', 'g')) < 8 then
    raise exception 'Falta un teléfono válido.' using errcode = 'P0001';
  end if;
  -- crude flood guard: max 5 requests per phone per hour, 200 per hour total
  if (select count(*) from public.reservas where telefono = v_tel and creada > now() - interval '1 hour') >= 5
     or (select count(*) from public.reservas where creada > now() - interval '1 hour') >= 200 then
    raise exception 'Demasiadas solicitudes. Escribinos por WhatsApp.' using errcode = 'P0001';
  end if;

  if v_codigo is null or v_codigo !~ '^LEN-[0-9]{4}-[A-Z0-9]{2,6}$'
     or exists (select 1 from public.reservas where codigo = v_codigo) then
    loop
      v_codigo := 'LEN-' || to_char(v_fecha, 'MMDD') || '-'
                  || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
      exit when not exists (select 1 from public.reservas where codigo = v_codigo);
    end loop;
  end if;

  insert into public.reservas (codigo, estado, fecha, hora_inicio, horas, invitados,
      paquete, tipo_evento, departamento, lugar, nombre, telefono, correo,
      total, anticipo, notas_cliente, cotizacion)
  values (v_codigo, 'solicitud', v_fecha, v_hora, v_horas, v_inv,
      left(p ->> 'paquete', 40), left(p ->> 'tipo_evento', 60), left(p ->> 'departamento', 60),
      left(p ->> 'lugar', 500), left(p ->> 'nombre', 120), v_tel, left(p ->> 'correo', 160),
      nullif(p ->> 'total','')::numeric, nullif(p ->> 'anticipo','')::numeric,
      left(p ->> 'notas', 1000),
      case when length(p::text) < 20000 then p else null end);
  return v_codigo;
end;
$$;
revoke all on function public.solicitar_reserva(jsonb) from public;
grant execute on function public.solicitar_reserva(jsonb) to anon, authenticated;

-- ------------------------------------------------------------
-- Public: busy time ranges for the calendar (no personal data)

create or replace function public.horarios_ocupados(p_desde date, p_hasta date)
returns table (fecha date, desde_min int, hasta_min int)
language sql stable security definer set search_path = public
as $$
  select r.fecha,
         greatest(0, (extract(epoch from r.hora_inicio)/60)::int - 120),
         least(1440, (extract(epoch from r.hora_inicio)/60)::int + (r.horas*60)::int + 120)
    from public.reservas r
   where r.estado in ('apartada','confirmada')
     and r.fecha between p_desde and least(p_hasta, p_desde + 400)
  union all
  select b.fecha,
         coalesce((extract(epoch from b.desde)/60)::int, 0),
         coalesce((extract(epoch from b.hasta)/60)::int, 1440)
    from public.bloqueos b
   where b.fecha between p_desde and least(p_hasta, p_desde + 400)
  order by 1, 2;
$$;
revoke all on function public.horarios_ocupados(date, date) from public;
grant execute on function public.horarios_ocupados(date, date) to anon, authenticated;
