# Revisión Operativa · Taquerías El Paisa

Aplicación web de una sola página, sin dependencias ni proceso de build.
Todo (HTML, CSS y JS) vive en `index.html`.

## Ejecutar en local

    npx serve .

## Modo de datos

La configuración está al inicio del `<script>` en `index.html`:

- **local** (actual): guarda en `localStorage`. Sirve para demostrar, no para operar.
- **sheets**: rellena `API` con la URL `/exec` de Apps Script.
- **supabase**: rellena `SUPABASE_URL` y `SUPABASE_KEY` (llave pública `anon`).

## Desplegar

    npx vercel --prod
