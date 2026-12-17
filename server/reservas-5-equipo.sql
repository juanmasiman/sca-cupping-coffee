-- LENTO! reservas, parte 5: equipo de baristas.
-- Lista de baristas con su tarifa por hora, turnos por evento,
-- propinas del evento (se reparten por partes iguales) y lo que se les pagó.
-- Cada barista entra a lento.cafe/equipo/ con su correo y ve solo lo suyo.
-- Se puede correr más de una vez.

create table if not exists public.baristas (
  id uuid primary key default gen_random_uuid(),
  creado timestamptz not null default now(),
  nombre text not null,
  telefono text,
  correo text not null,
  tarifa_hora numeric(8,2) not null default 0,
  activo boolean not null default true
);
create unique index if not exists baristas_correo on public.baristas (lower(correo));

create table if not exists public.turnos (
  id uuid primary key default gen_random_uuid(),
  creado timestamptz not null default now(),
  reserva_id uuid not null references public.reservas(id) on delete cascade,
  barista_id uuid not null references public.baristas(id) on delete restrict,
  horas numeric(4,1) not null check (horas between 0 and 16),
  tarifa_hora numeric(8,2) not null default 0,
  pagado date,
  pago_ref text,
  unique (reserva_id, barista_id)
);
create index if not exists turnos_barista on public.turnos (barista_id);

alter table public.reservas add column if not exists propinas numeric(10,2) not null default 0;

create or replace function public.mi_barista_id()
returns uuid language sql stable security definer set search_path = public
as $$
  select id from public.baristas
  where activo and lower(correo) = lower(coalesce(auth.jwt() ->> 'email', ''))
  limit 1;
$$;
revoke all on function public.mi_barista_id() from public;
grant execute on function public.mi_barista_id() to authenticated;

alter table public.baristas enable row level security;
drop policy if exists "admin baristas" on public.baristas;
create policy "admin baristas" on public.baristas
  for all using (public.es_admin_lento()) with check (public.es_admin_lento());
drop policy if exists "barista se ve" on public.baristas;
create policy "barista se ve" on public.baristas
  for select using (id = public.mi_barista_id());

alter table public.turnos enable row level security;
drop policy if exists "admin turnos" on public.turnos;
create policy "admin turnos" on public.turnos
  for all using (public.es_admin_lento()) with check (public.es_admin_lento());
drop policy if exists "barista ve sus turnos" on public.turnos;
create policy "barista ve sus turnos" on public.turnos
  for select using (barista_id = public.mi_barista_id());

-- Lo que ve el barista de cada evento suyo, sin datos de pago del cliente.
create or replace function public.mis_turnos()
returns table (
  turno_id uuid, fecha date, hora_inicio time, horas_evento numeric, invitados int,
  baristas int, personas_atendidas numeric, tipo_evento text, paquete text,
  departamento text, lugar text, mapa text, contacto_dia text, estado text,
  horas numeric, tarifa_hora numeric, pago numeric, propina numeric,
  pagado date, pago_ref text, comentarios jsonb
)
language sql stable security definer set search_path = public
as $$
  with yo as (select public.mi_barista_id() as id),
  n as (select reserva_id, count(*)::int as k from public.turnos group by reserva_id)
  select t.id, r.fecha, r.hora_inicio, r.horas, r.invitados,
         n.k, round(r.invitados::numeric / n.k, 1), r.tipo_evento, r.paquete,
         r.departamento, r.lugar, r.mapa, r.contacto_dia, r.estado,
         t.horas, t.tarifa_hora, round(t.horas * t.tarifa_hora, 2),
         round(coalesce(r.propinas, 0) / n.k, 2),
         t.pagado, t.pago_ref, r.comentarios
  from public.turnos t
  join yo on t.barista_id = yo.id
  join public.reservas r on r.id = t.reserva_id
  join n on n.reserva_id = t.reserva_id
  where r.estado in ('apartada','confirmada','realizada')
  order by r.fecha, r.hora_inicio;
$$;
revoke all on function public.mis_turnos() from public;
grant execute on function public.mis_turnos() to authenticated;
