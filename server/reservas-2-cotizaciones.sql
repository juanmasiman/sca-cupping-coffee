-- LENTO! carrito — reservas, parte 2: cotizaciones sin enviar
--
-- Run after server/reservas.sql. Safe to run again.
--
-- The quote now asks for name, WhatsApp and email before it shows the
-- summary. At that moment the page calls guardar_cotizacion(): the quote
-- is stored with estado 'cotizacion' (sin enviar), so the owner can follow
-- up even if the person never sends it. When they press WhatsApp or
-- correo, solicitar_reserva() turns that same row into a 'solicitud'.
-- Rows are matched by `lead`, a random id the browser keeps per quote.

alter table public.reservas add column if not exists lead uuid;
create unique index if not exists reservas_lead on public.reservas (lead) where lead is not null;
alter table public.reservas add column if not exists recordatorio date;

alter table public.reservas drop constraint if exists reservas_estado_check;
alter table public.reservas add constraint reservas_estado_check
  check (estado in ('cotizacion','solicitud','apartada','confirmada','realizada','cancelada'));

-- Shared validation + write. p_estado is 'cotizacion' or 'solicitud'.
create or replace function public._guardar_reserva(p jsonb, p_estado text)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_fecha date := (p ->> 'fecha')::date;
  v_hora time := (p ->> 'hora_inicio')::time;
  v_horas numeric := (p ->> 'horas')::numeric;
  v_inv int := (p ->> 'invitados')::int;
  v_tel text := left(coalesce(p ->> 'telefono',''), 40);
  v_mail text := left(lower(trim(coalesce(p ->> 'correo',''))), 160);
  v_nom text := left(trim(coalesce(p ->> 'nombre','')), 120);
  v_codigo text := p ->> 'codigo';
  v_lead uuid;
  v_row public.reservas%rowtype;
  hoy date := (now() at time zone 'America/El_Salvador')::date;
begin
  begin v_lead := (p ->> 'lead')::uuid; exception when others then v_lead := null; end;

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
  if v_inv < 10 or v_inv > (case when p_estado = 'solicitud' then 200 else 5000 end) then
    raise exception 'Cantidad de personas fuera de rango.' using errcode = 'P0001';
  end if;
  if length(regexp_replace(v_tel, '\D', '', 'g')) < 8 then
    raise exception 'Falta un teléfono válido.' using errcode = 'P0001';
  end if;
  if v_mail !~ '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' then
    raise exception 'Falta un correo válido.' using errcode = 'P0001';
  end if;
  if length(v_nom) < 2 then
    raise exception 'Falta tu nombre.' using errcode = 'P0001';
  end if;

  if v_lead is not null then
    select * into v_row from public.reservas where lead = v_lead;
  end if;

  -- flood guard only for new rows
  if v_row.id is null and (
       (select count(*) from public.reservas where telefono = v_tel and creada > now() - interval '1 hour') >= 10
    or (select count(*) from public.reservas where creada > now() - interval '1 hour') >= 300) then
    raise exception 'Demasiadas solicitudes. Escribinos por WhatsApp.' using errcode = 'P0001';
  end if;

  -- a held or finished booking is never touched from the public page
  if v_row.id is not null and v_row.estado not in ('cotizacion','solicitud') then
    return v_row.codigo;
  end if;

  if v_codigo is null or v_codigo !~ '^LEN-[0-9]{4}-[A-Z0-9]{2,6}$'
     or exists (select 1 from public.reservas where codigo = v_codigo
                and (v_row.id is null or id <> v_row.id)) then
    loop
      v_codigo := 'LEN-' || to_char(v_fecha, 'MMDD') || '-'
                  || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
      exit when not exists (select 1 from public.reservas where codigo = v_codigo);
    end loop;
  end if;

  if v_row.id is null then
    insert into public.reservas (lead, codigo, estado, fecha, hora_inicio, horas, invitados,
        paquete, tipo_evento, departamento, lugar, nombre, telefono, correo,
        total, anticipo, notas_cliente, cotizacion)
    values (v_lead, v_codigo, p_estado, v_fecha, v_hora, v_horas, v_inv,
        left(p ->> 'paquete', 40), left(p ->> 'tipo_evento', 60), left(p ->> 'departamento', 60),
        left(p ->> 'lugar', 500), v_nom, v_tel, v_mail,
        nullif(p ->> 'total','')::numeric, nullif(p ->> 'anticipo','')::numeric,
        left(p ->> 'notas', 1500),
        case when length(p::text) < 20000 then p else null end);
  else
    update public.reservas set
        codigo = v_codigo,
        estado = case when p_estado = 'solicitud' then 'solicitud' else estado end,
        fecha = v_fecha, hora_inicio = v_hora, horas = v_horas, invitados = v_inv,
        paquete = left(p ->> 'paquete', 40), tipo_evento = left(p ->> 'tipo_evento', 60),
        departamento = left(p ->> 'departamento', 60), lugar = left(p ->> 'lugar', 500),
        nombre = v_nom, telefono = v_tel, correo = v_mail,
        total = nullif(p ->> 'total','')::numeric, anticipo = nullif(p ->> 'anticipo','')::numeric,
        notas_cliente = left(p ->> 'notas', 1500),
        cotizacion = case when length(p::text) < 20000 then p else null end
      where id = v_row.id;
  end if;
  return v_codigo;
end;
$$;
revoke all on function public._guardar_reserva(jsonb, text) from public, anon, authenticated;

create or replace function public.guardar_cotizacion(p jsonb)
returns text language sql security definer set search_path = public
as $$ select public._guardar_reserva(p, 'cotizacion'); $$;
revoke all on function public.guardar_cotizacion(jsonb) from public;
grant execute on function public.guardar_cotizacion(jsonb) to anon, authenticated;

create or replace function public.solicitar_reserva(p jsonb)
returns text language sql security definer set search_path = public
as $$ select public._guardar_reserva(p, 'solicitud'); $$;
revoke all on function public.solicitar_reserva(jsonb) from public;
grant execute on function public.solicitar_reserva(jsonb) to anon, authenticated;
