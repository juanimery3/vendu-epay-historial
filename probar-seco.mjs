// Prueba en seco: base en memoria (PGLITE), esquema + estatus + ventas con pocas máquinas.
// No escribe en Supabase. Uso: PGLITE=1 LIMITE_MAQUINAS=3 node probar-seco.mjs
import { readFile } from "node:fs/promises";
import { conectar } from "./src/db.js";
import { Epay, freno } from "./src/epay.js";
import { tareaEstatus } from "./src/tareas/estatus.js";
import { tareaVentas } from "./src/tareas/ventas.js";
const db = await conectar();
await db.exec(await readFile(new URL("./sql/001_esquema.sql", import.meta.url), "utf8"));
const epay = new Epay({ cuenta: "epayuno", usuario: process.env.EPAYUNO_USER, clave: process.env.EPAYUNO_PASS, token: process.env.EPAYUNO_API_TOKEN });
const t0 = Date.now();
for (const [nombre, fn] of [["estatus", tareaEstatus], ["ventas", tareaVentas]]) {
  const a = freno.llamadas;
  try {
    const r = await fn(db, epay);
    console.log(nombre, "->", JSON.stringify(r).slice(0, 300), "| llamadas", freno.llamadas - a);
  } catch (e) { console.log(nombre, "ERROR", e.message); }
}
const v = await db.query("select count(*)::int n, max(fecha) ultima from epay.ventas");
console.log("ventas guardadas en memoria:", JSON.stringify(v.rows[0]), "| logins", epay.logins, "| fallos", freno.fallos, "| cortado", freno.cortado, "| errores", JSON.stringify(freno.errores), "|", ((Date.now() - t0) / 1000).toFixed(0), "s");
await db.end();
