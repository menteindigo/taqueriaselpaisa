-- ============================================================================
-- Revisión Operativa · Taquerías El Paisa
-- Esquema completo para Supabase.
--
-- Cómo aplicarlo:
--   Panel de Supabase → SQL Editor → New query → pega todo esto → Run.
--   Es idempotente: puedes volver a ejecutarlo sin romper nada.
-- ============================================================================

create extension if not exists pgcrypto with schema extensions;

-- Esquema privado: PostgREST no lo expone, así que nada de aquí es
-- alcanzable con la llave pública.
create schema if not exists interno;

-- ----------------------------------------------------------------------------
-- Tablas
-- ----------------------------------------------------------------------------

create table if not exists public.revisiones (
  id        text primary key,          -- lo genera el cliente; permite reintentos sin duplicar
  creado_en timestamptz not null default now(),
  fecha     date,
  sucursal  text,
  area_id   text,
  momento   text,
  score     int,
  datos     jsonb not null             -- la revisión completa, tal cual la manda la app
);

create index if not exists revisiones_fecha_idx    on public.revisiones (fecha desc);
create index if not exists revisiones_sucursal_idx on public.revisiones (sucursal);

create table if not exists public.config (
  id             smallint primary key default 1 check (id = 1),
  clave_hash     text,                 -- bcrypt; nunca la clave en claro
  catalogo       jsonb,
  actualizado_en timestamptz not null default now()
);

insert into public.config (id) values (1) on conflict (id) do nothing;

-- ----------------------------------------------------------------------------
-- Cierre de acceso directo
--
-- La llave "anon" viaja dentro del HTML, así que es pública por definición.
-- Con RLS activo y sin políticas, esa llave no puede leer ni escribir las
-- tablas por su cuenta: sólo puede llamar a las funciones de más abajo.
-- ----------------------------------------------------------------------------

alter table public.revisiones enable row level security;
alter table public.config     enable row level security;

revoke all on public.revisiones from anon, authenticated;
revoke all on public.config     from anon, authenticated;

-- ----------------------------------------------------------------------------
-- Verificación de clave (privada)
-- ----------------------------------------------------------------------------

create or replace function interno.clave_ok(p_clave text)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select exists (
    select 1
      from public.config
     where id = 1
       and clave_hash is not null
       and clave_hash = extensions.crypt(p_clave, clave_hash)
  );
$$;

-- ----------------------------------------------------------------------------
-- guardar_revision · body {"rev": {...}}
-- ----------------------------------------------------------------------------

create or replace function public.guardar_revision(rev jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if rev is null or rev->>'id' is null then
    return jsonb_build_object('ok', false, 'error', 'Revisión inválida.');
  end if;

  insert into public.revisiones (id, fecha, sucursal, area_id, momento, score, datos)
  values (
    rev->>'id',
    nullif(rev->>'fecha', '')::date,
    rev->>'sucursal',
    rev->>'areaId',
    rev->>'momento',
    nullif(rev->>'score', '')::int,
    rev
  )
  on conflict (id) do nothing;   -- la cola de pendientes reintenta; no duplicamos

  return jsonb_build_object('ok', true);
end;
$$;

-- ----------------------------------------------------------------------------
-- obtener_resultados · body {"clave": "..."}
--
-- Si todavía no hay clave definida, la primera que llegue queda registrada.
-- Es el comportamiento que la propia app le promete al usuario en pantalla.
-- ----------------------------------------------------------------------------

create or replace function public.obtener_resultados(clave text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  h     text;
  filas jsonb;
begin
  if clave is null or length(trim(clave)) < 4 then
    return jsonb_build_object('ok', false, 'error', 'La clave debe tener al menos 4 caracteres.');
  end if;

  select clave_hash into h from public.config where id = 1;

  if h is null then
    update public.config
       set clave_hash     = extensions.crypt(clave, extensions.gen_salt('bf')),
           actualizado_en = now()
     where id = 1;
  elsif h <> extensions.crypt(clave, h) then
    return jsonb_build_object('ok', false, 'error', 'Clave incorrecta.');
  end if;

  -- El panel filtra como mucho a 90 días; 180 deja margen de sobra
  -- sin arrastrar el historial completo en cada consulta.
  select coalesce(jsonb_agg(datos order by creado_en desc), '[]'::jsonb)
    into filas
    from public.revisiones
   where fecha >= current_date - 180;

  return jsonb_build_object('ok', true, 'revisiones', filas);
end;
$$;

-- ----------------------------------------------------------------------------
-- obtener_catalogo · body {}
-- ----------------------------------------------------------------------------

create or replace function public.obtener_catalogo()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  c jsonb;
begin
  select catalogo into c from public.config where id = 1;

  -- Sin catálogo guardado, la app se queda con el que trae dentro.
  if c is null then
    return jsonb_build_object('ok', false);
  end if;

  return jsonb_build_object('ok', true, 'catalogo', c);
end;
$$;

-- ----------------------------------------------------------------------------
-- guardar_catalogo · body {"clave": "...", "catalogo": {...}}
-- ----------------------------------------------------------------------------

create or replace function public.guardar_catalogo(clave text, catalogo jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not interno.clave_ok(clave) then
    return jsonb_build_object('ok', false, 'error', 'Clave incorrecta.');
  end if;

  if catalogo is null or catalogo->'areas' is null then
    return jsonb_build_object('ok', false, 'error', 'Catálogo inválido.');
  end if;

  update public.config
     set catalogo       = guardar_catalogo.catalogo,
         actualizado_en = now()
   where id = 1;

  return jsonb_build_object('ok', true);
end;
$$;

-- ----------------------------------------------------------------------------
-- cambiar_clave · body {"actual": "...", "nueva": "..."}
-- ----------------------------------------------------------------------------

create or replace function public.cambiar_clave(actual text, nueva text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not interno.clave_ok(actual) then
    return jsonb_build_object('ok', false, 'error', 'Clave actual incorrecta.');
  end if;

  if nueva is null or length(trim(nueva)) < 4 then
    return jsonb_build_object('ok', false, 'error', 'La clave nueva debe tener al menos 4 caracteres.');
  end if;

  update public.config
     set clave_hash     = extensions.crypt(nueva, extensions.gen_salt('bf')),
         actualizado_en = now()
   where id = 1;

  return jsonb_build_object('ok', true);
end;
$$;

-- ----------------------------------------------------------------------------
-- Permisos: sólo estas cinco funciones quedan expuestas.
-- ----------------------------------------------------------------------------

revoke all on function public.guardar_revision(jsonb)          from public;
revoke all on function public.obtener_resultados(text)         from public;
revoke all on function public.obtener_catalogo()               from public;
revoke all on function public.guardar_catalogo(text, jsonb)    from public;
revoke all on function public.cambiar_clave(text, text)        from public;
revoke all on function interno.clave_ok(text)                  from public;

grant execute on function public.guardar_revision(jsonb)       to anon, authenticated;
grant execute on function public.obtener_resultados(text)      to anon, authenticated;
grant execute on function public.obtener_catalogo()            to anon, authenticated;
grant execute on function public.guardar_catalogo(text, jsonb) to anon, authenticated;
grant execute on function public.cambiar_clave(text, text)     to anon, authenticated;
