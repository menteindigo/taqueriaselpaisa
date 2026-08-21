# Conectar la app a Supabase

El SQL de `esquema.sql` está validado contra PostgreSQL 17: crea las tablas,
las cinco funciones RPC que la app llama, y cierra el acceso directo a los
datos (la llave pública solo puede ejecutar esas funciones).

## Pasos (una sola vez, ~5 minutos)

1. Crea una cuenta/proyecto en https://supabase.com (plan gratuito sirve).
   Apunta la contraseña de la base de datos que te pide al crearlo.

2. En el panel del proyecto: **SQL Editor → New query**, pega todo el
   contenido de `esquema.sql` y presiona **Run**. Debe terminar sin errores.
   (Puedes volver a ejecutarlo cuando quieras; es idempotente.)

3. En **Project Settings → API** copia dos valores:
   - **Project URL** (algo como `https://abcdefgh.supabase.co`)
   - **anon public** key (empieza con `eyJ...`)

4. Ábrelos en `index.html`, líneas ~149-151, y rellena:

       var SUPABASE_URL = "https://abcdefgh.supabase.co";
       var SUPABASE_KEY = "eyJ...";

   Deja `API` vacía. Guarda, haz commit y despliega.

## Cómo funciona la clave de dirección

- La primera clave que alguien escriba en "Acceso dirección" queda
  registrada (con hash bcrypt, nunca en claro). Defínela tú antes de
  repartir el enlace.
- Se cambia desde la propia app (panel → cambiar clave) o borrando
  `clave_hash` en la tabla `config` para empezar de nuevo.

## Qué guarda cada tabla

- `revisiones`: una fila por revisión terminada, con el JSON completo que
  manda la app más columnas extraídas (fecha, sucursal, área, score) para
  poder consultar con SQL normal.
- `config`: una sola fila con el hash de la clave y el catálogo editado
  desde el panel (si nunca lo editan, la app usa el que trae dentro).

## Nota sobre la llave "anon"

Va dentro del HTML, así que cualquiera que abra la página puede verla.
Eso es normal y está previsto: esa llave solo permite ejecutar las cinco
funciones (guardar una revisión, leer resultados con clave, etc.), nunca
leer o borrar las tablas directamente. La llave `service_role` — esa sí
secreta — no se usa aquí para nada; no la pongas nunca en el HTML.
