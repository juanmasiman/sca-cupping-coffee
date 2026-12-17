-- LENTO! reservas, parte 4: hoja del evento en el panel.
-- Cuándo enviaron la cotización, pagos, ubicación, contacto del día,
-- comentarios con fecha y la lista de empaque marcada.
-- Se puede correr más de una vez.

alter table public.reservas add column if not exists enviada timestamptz;
alter table public.reservas add column if not exists pago_final_recibido date;
alter table public.reservas add column if not exists reembolso date;
alter table public.reservas add column if not exists pago_ref text;
alter table public.reservas add column if not exists mapa text;
alter table public.reservas add column if not exists contacto_dia text;
alter table public.reservas add column if not exists comentarios jsonb not null default '[]'::jsonb;
alter table public.reservas add column if not exists empaque jsonb not null default '{}'::jsonb;

-- La hora de envío se anota sola la primera vez que deja de ser "sin enviar".
create or replace function public.reservas_marca_enviada()
returns trigger language plpgsql as $$
begin
  if new.estado <> 'cotizacion' and new.enviada is null then
    new.enviada := now();
  end if;
  return new;
end $$;
drop trigger if exists reservas_marca_enviada on public.reservas;
create trigger reservas_marca_enviada before insert or update on public.reservas
  for each row execute function public.reservas_marca_enviada();

-- Las que ya estaban enviadas: la mejor aproximación es la última actualización.
update public.reservas set enviada = actualizada
  where estado <> 'cotizacion' and enviada is null;
