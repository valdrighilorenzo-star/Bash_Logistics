// Importación de saldos iniciales (docs/modulos/inventario.md, 7.6). El
// navegador lee el CSV, marca los repetidos sobre el archivo entero y lo
// parte en ajustes por conteo de TOPE_LINEAS filas; la base valida cada fila
// con inventario_importar_conteo, primero en simulacro.

import { normalizar, PREFIJO_EJEMPLO } from '../../crm/lib/importador'
import { normalizarCodigo } from '../../productos/lib/codigo'
import { leerDecimal, type SeparadorDecimal } from '../../productos/lib/numeros'
import { errorDeFila } from './errores'
import { leerLote } from './lotes'
import { TOPE_LINEAS } from './tipos'

export const TOPE_FILAS = 20000

export const COLUMNAS = ['codigo', 'cantidad', 'unidad', 'lote', 'vencimiento', 'costo_unitario'] as const
export type Columna = (typeof COLUMNAS)[number]

export const ENCABEZADOS: Record<Columna, string> = {
  codigo: 'Código',
  cantidad: 'Cantidad',
  unidad: 'Unidad',
  lote: 'Lote',
  vencimiento: 'Vence',
  costo_unitario: 'Costo unitario',
}

// «Costo promedio» es la columna del exportador de saldos, que sirve de plantilla
const ALIAS: Record<string, Columna> = {
  'codigo': 'codigo', 'cantidad': 'cantidad', 'unidad': 'unidad', 'lote': 'lote', 'serie': 'lote',
  'vence': 'vencimiento', 'vencimiento': 'vencimiento', 'costo unitario': 'costo_unitario', 'costo promedio': 'costo_unitario',
}
// Columnas del exportador de saldos que no se importan
const IGNORADAS = new Set(['producto', 'bodega', 'valor', 'moneda'])

// Lo que recibe inventario_importar_conteo por fila
export type FilaRpc = {
  fila: number
  codigo: string
  cantidad: string
  unidad: string | null
  lote: string | null
  vencimiento: string | null
  costo_unitario: string | null
}

export type FilaMapeada = { fila: number; codigo: string; lote: string | null; errores: string[]; datos: FilaRpc }

export type Mapeo = { error: string | null; filas: FilaMapeada[]; omitidas: number; costoIgnorado?: boolean }

/** Plantilla con una fila de ejemplo que la importación omite. */
export function plantilla(verCostos: boolean): string[][] {
  const columnas = COLUMNAS.filter((c) => verCostos || c !== 'costo_unitario')
  const ejemplo: Record<Columna, string> = {
    codigo: PREFIJO_EJEMPLO + 'A100', cantidad: '12', unidad: 'und', lote: '', vencimiento: '', costo_unitario: '1.250,5',
  }
  return [columnas.map((c) => ENCABEZADOS[c]), columnas.map((c) => ejemplo[c])]
}

/** AAAA-MM-DD o DD/MM/AAAA (como la deja Excel) a AAAA-MM-DD; null si no es una fecha. */
export function leerFecha(texto: string): string | null {
  const iso = /^(\d{4})-(\d{2})-(\d{2})$/.exec(texto)
  const local = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(texto)
  const p = iso ? [iso[1], iso[2], iso[3]] : local ? [local[3], local[2], local[1]] : null
  if (!p) return null
  const [a, m, d] = p.map(Number)
  const f = new Date(Date.UTC(a, m - 1, d))
  if (f.getUTCFullYear() !== a || f.getUTCMonth() !== m - 1 || f.getUTCDate() !== d) return null
  return f.toISOString().slice(0, 10)
}

const desneutralizar = (v: string) => (/^'[=+\-@\t\r]/.test(v) ? v.slice(1) : v)

function decimal(v: string, separador: SeparadorDecimal, decimales: number): string | null {
  const n = leerDecimal(v, separador)
  if (n === null || n.startsWith('-')) return null
  const [enteros, dec = ''] = n.split('.')
  return enteros.length > 12 || dec.length > decimales ? null : n
}

export function mapear(e: { filas: string[][]; unidades: { clave: string; nombre: string }[]; separador: SeparadorDecimal; verCostos: boolean }): Mapeo {
  const vacio = { filas: [], omitidas: 0 }
  if (e.filas.length === 0) return { error: 'El archivo está vacío', ...vacio }
  if (e.filas.length - 1 > TOPE_FILAS) return { error: `El archivo supera ${TOPE_FILAS.toLocaleString('es-CO')} filas`, ...vacio }

  const mapa: Partial<Record<Columna, number>> = {}
  const errEnc: string[] = []
  e.filas[0].forEach((enc, i) => {
    const n = normalizar(enc)
    if (n === '' || IGNORADAS.has(n)) return
    const col = ALIAS[n]
    if (!col) errEnc.push(`Columna desconocida: ${enc}`)
    else if (mapa[col] !== undefined) errEnc.push(`Columna repetida: ${enc}`)
    else mapa[col] = i
  })
  if (mapa.codigo === undefined) errEnc.push('Falta la columna Código')
  if (mapa.cantidad === undefined) errEnc.push('Falta la columna Cantidad')
  if (errEnc.length > 0) return { error: errEnc.join('; '), ...vacio }

  const salida: FilaMapeada[] = []
  let omitidas = 0
  for (let r = 1; r < e.filas.length; r++) {
    const fila = e.filas[r]
    if (fila.every((x) => x.trim() === '')) continue
    const celda = (c: Columna) => {
      const i = mapa[c]
      return i === undefined ? '' : desneutralizar((fila[i] ?? '').trim())
    }
    const codigo = normalizarCodigo(celda('codigo'))
    if (codigo.startsWith(PREFIJO_EJEMPLO)) {
      omitidas++
      continue
    }
    const errores: string[] = []
    if (!codigo) errores.push('Falta el código')
    const cantidadTxt = celda('cantidad')
    const cantidad = decimal(cantidadTxt, e.separador, 6)
    if (cantidad === null) errores.push(cantidadTxt ? `Cantidad no válida: ${cantidadTxt}` : 'Falta la cantidad')
    const unidadTxt = celda('unidad')
    let unidad: string | null = null
    if (unidadTxt) {
      const n = normalizar(unidadTxt)
      unidad = e.unidades.find((u) => u.clave === unidadTxt.toLowerCase() || normalizar(u.nombre) === n)?.clave ?? null
      if (!unidad) errores.push(`Unidad desconocida: ${unidadTxt}`)
    }
    const l = leerLote(celda('lote'))
    if (!l.ok) errores.push(`Lote no válido: ${celda('lote')}`)
    const lote = l.ok ? l.lote : null
    const venceTxt = celda('vencimiento')
    const vencimiento = venceTxt ? leerFecha(venceTxt) : null
    if (venceTxt && !vencimiento) errores.push(`Fecha de vencimiento no válida: ${venceTxt}`)
    // Sin permiso la base rechaza el costo y aborta la importación: no se lee
    const costoTxt = e.verCostos ? celda('costo_unitario') : ''
    const costo = costoTxt ? decimal(costoTxt, e.separador, 4) : null
    if (costoTxt && costo === null) errores.push(`Costo no válido: ${costoTxt}`)
    const num = r + 1
    salida.push({
      fila: num,
      codigo,
      lote,
      errores,
      datos: { fila: num, codigo, cantidad: cantidad ?? '', unidad, lote, vencimiento, costo_unitario: costo },
    })
  }
  marcarRepetidos(salida)
  return { error: null, filas: salida, omitidas, costoIgnorado: !e.verCostos && mapa.costo_unitario !== undefined }
}

/** El mismo código y lote en el archivo entero: todas las implicadas quedan con error. */
export function marcarRepetidos(filas: FilaMapeada[]): void {
  const grupos = new Map<string, FilaMapeada[]>()
  for (const f of filas) {
    if (!f.codigo) continue
    const k = `${f.codigo}|${f.lote ?? ''}`
    grupos.set(k, [...(grupos.get(k) ?? []), f])
  }
  for (const g of grupos.values()) {
    if (g.length < 2) continue
    const msg = `Producto y lote repetidos en las filas ${g.map((f) => f.fila).join(', ')}`
    for (const f of g) f.errores.push(msg)
  }
}

/** Las filas sin error, en grupos de un documento cada uno. */
export function partirEnDocumentos(filas: FilaMapeada[], tope = TOPE_LINEAS): FilaRpc[][] {
  const buenas = filas.filter((f) => f.errores.length === 0).map((f) => f.datos)
  const salida: FilaRpc[][] = []
  for (let i = 0; i < buenas.length; i += tope) salida.push(buenas.slice(i, i + tope))
  return salida
}

export const referenciaImportacion = (i: number, total: number) => `Saldos iniciales ${i + 1} de ${total}`

export type FilaResultado = { fila: number; accion: 'crear' | 'error'; errores: string[] }

/** Lee la respuesta de inventario_importar_conteo sin confiar en su forma. */
export function leerRespuesta(data: unknown): FilaResultado[] {
  const d = (typeof data === 'object' && data !== null ? data : {}) as { filas?: unknown }
  if (!Array.isArray(d.filas)) throw new Error('respuesta_importar')
  return d.filas.map((x: unknown) => {
    const f = (typeof x === 'object' && x !== null ? x : {}) as Record<string, unknown>
    return {
      fila: Number(f.fila),
      accion: f.accion === 'crear' ? 'crear' : 'error',
      errores: Array.isArray(f.errores) ? f.errores.map(errorDeFila) : [],
    }
  })
}

/** Resultado por fila del archivo: los errores del navegador y lo que dijo la base. */
export function combinar(mapeadas: FilaMapeada[], base: FilaResultado[]): FilaResultado[] {
  const porFila = new Map(base.map((f) => [f.fila, f]))
  return mapeadas.map((m) => {
    if (m.errores.length > 0) return { fila: m.fila, accion: 'error', errores: m.errores }
    return porFila.get(m.fila) ?? { fila: m.fila, accion: 'error', errores: ['No se procesó'] }
  })
}

export function contar(filas: FilaResultado[]): { crear: number; error: number } {
  const crear = filas.filter((f) => f.accion === 'crear').length
  return { crear, error: filas.length - crear }
}

/** Reporte CSV. Una fila sin resultado final no se escribió. */
export function filasReporte(mapeadas: FilaMapeada[], previa: FilaResultado[], final: FilaResultado[]): string[][] {
  const fin = new Map(final.map((f) => [f.fila, f]))
  const orig = new Map(mapeadas.map((m) => [m.fila, m]))
  return [
    ['Fila', 'Código', 'Lote', 'Resultado'],
    ...previa.map((p) => {
      const f = fin.get(p.fila)
      const r = f ?? p
      const resultado = r.accion === 'error' ? r.errores.join('; ') : f ? 'escrita' : 'no escrita'
      return [String(p.fila), orig.get(p.fila)?.codigo ?? '', orig.get(p.fila)?.lote ?? '', resultado]
    }),
  ]
}
