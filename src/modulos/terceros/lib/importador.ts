import { calcularDv, esTipoDocumento, formatearDocumento, leerDocumento, TIPOS_DOCUMENTO, type TipoDocumento } from '../../../lib/documento'
import { esCodigoMoneda } from '../../../lib/moneda'
import { lotes, normalizar, PREFIJO_EJEMPLO } from '../../crm/lib/importador'
import { leerBooleano } from '../../productos/lib/importador'
import { errorDeFila } from './errores'
import { leerPlazo } from './validacion'
import type { Naturaleza, NombreRol } from './tipos'

// Importador CSV de terceros (docs/modulos/terceros.md, 5.5). El navegador
// mapea cada fila al formato de terceros_importar y marca los repetidos sobre
// el archivo entero; crear, actualizar o sin cambio, y las reglas de cada
// columna, las decide la base, primero en simulacro. Una celda vacía no
// cambia lo guardado.

export { lotes, PREFIJO_EJEMPLO }

// El tope de terceros_exportar: lo exportado se reimporta entero
export const TOPE_FILAS = 10000
export const TAMANO_LOTE = 100

// En el orden de la plantilla y del exportador
export const COLUMNAS = [
  'naturaleza', 'tipo_documento', 'numero_documento', 'digito_verificacion', 'razon_social', 'nombres', 'apellidos',
  'nombre_comercial', 'email', 'telefono', 'direccion', 'municipio', 'codigo_municipio', 'pais', 'responsable_iva',
  'regimen_simple', 'gran_contribuyente', 'autorretenedor', 'cliente', 'plazo_cliente', 'moneda_cliente',
  'proveedor', 'plazo_proveedor', 'moneda_proveedor', 'notas', 'archivado',
] as const
export type Columna = (typeof COLUMNAS)[number]

export const ENCABEZADOS: Record<Columna, string> = {
  naturaleza: 'Naturaleza', tipo_documento: 'Tipo de documento', numero_documento: 'Número', digito_verificacion: 'DV',
  razon_social: 'Razón social', nombres: 'Nombres', apellidos: 'Apellidos', nombre_comercial: 'Nombre comercial',
  email: 'Correo', telefono: 'Teléfono', direccion: 'Dirección', municipio: 'Municipio',
  codigo_municipio: 'Código de municipio', pais: 'País', responsable_iva: 'Responsable de IVA',
  regimen_simple: 'Régimen simple', gran_contribuyente: 'Gran contribuyente', autorretenedor: 'Autorretenedor',
  cliente: 'Cliente', plazo_cliente: 'Plazo cliente', moneda_cliente: 'Moneda cliente', proveedor: 'Proveedor',
  plazo_proveedor: 'Plazo proveedor', moneda_proveedor: 'Moneda proveedor', notas: 'Notas', archivado: 'Archivado',
}

const ALIAS: Record<string, Columna> = {
  ...Object.fromEntries(COLUMNAS.map((c) => [normalizar(ENCABEZADOS[c]), c])),
  'tipo documento': 'tipo_documento',
  'numero de documento': 'numero_documento',
  'documento': 'numero_documento',
  'digito de verificacion': 'digito_verificacion',
  'email': 'email',
  'correo electronico': 'email',
  'ciudad': 'municipio',
}

// Códigos de la factura electrónica (2.2, a confirmar con Facturación)
const CODIGO_DIAN: Record<TipoDocumento, string> = {
  cc: '13', ce: '22', ti: '12', nit: '31', pas: '41', pep: '47', ppt: '48', nit_ext: '50', doc_ext: '42',
}

/** La clave, el nombre, la sigla o el código DIAN. */
export function leerTipo(v: string): TipoDocumento | null {
  const n = normalizar(v)
  if (esTipoDocumento(n)) return n
  return TIPOS_DOCUMENTO.find((t) => normalizar(t.nombre) === n || normalizar(t.sigla) === n || CODIGO_DIAN[t.clave] === n)?.clave ?? null
}

type DatosRol = { condicion_pago_dias?: number; moneda?: string }

// Lo que recibe terceros_importar por fila; una clave ausente no cambia nada
export type FilaRpc = {
  fila: number
  naturaleza?: Naturaleza
  tipo_documento?: TipoDocumento
  numero_documento?: string
  digito_verificacion?: string
  razon_social?: string
  nombres?: string
  apellidos?: string
  nombre_comercial?: string
  email?: string
  telefono?: string
  direccion?: string
  municipio?: string
  codigo_municipio?: string
  pais?: string
  responsable_iva?: boolean
  regimen_simple?: boolean
  gran_contribuyente?: boolean
  autorretenedor?: boolean
  notas?: string
  archivado?: boolean
  roles?: Partial<Record<NombreRol, DatosRol>>
}

export type FilaMapeada = {
  fila: number
  // Documento como venía en el archivo y como queda
  original: string
  documento: string | null
  errores: string[]
  datos: FilaRpc
}

export type Mapeo = {
  // Error que invalida el archivo entero
  error: string | null
  filas: FilaMapeada[]
  omitidas: number
}

// Revierte la neutralización de fórmulas de csv.ts
const desneutralizar = (v: string) => (/^'[=+\-@\t\r]/.test(v) ? v.slice(1) : v)

const TEXTOS = [
  'razon_social', 'nombres', 'apellidos', 'nombre_comercial', 'email', 'telefono', 'direccion', 'municipio',
  'codigo_municipio', 'pais', 'notas',
] as const

function mapearEncabezados(enc: string[]): { mapa: Partial<Record<Columna, number>>; errores: string[] } {
  const mapa: Partial<Record<Columna, number>> = {}
  const errores: string[] = []
  enc.forEach((e, i) => {
    const n = normalizar(e)
    if (n === '') return
    const col = ALIAS[n]
    if (!col) errores.push(`Columna desconocida: ${e}`)
    else if (mapa[col] !== undefined) errores.push(`Columna repetida: ${e}`)
    else mapa[col] = i
  })
  if (mapa.tipo_documento === undefined || mapa.numero_documento === undefined) errores.push('Faltan las columnas Tipo de documento y Número')
  return { mapa, errores }
}

export function mapear(filas: string[][]): Mapeo {
  const vacio = { filas: [], omitidas: 0 }
  if (filas.length === 0) return { error: 'El archivo está vacío', ...vacio }
  if (filas.length - 1 > TOPE_FILAS) return { error: `El archivo supera ${TOPE_FILAS.toLocaleString('es-CO')} filas`, ...vacio }
  const { mapa, errores: errEnc } = mapearEncabezados(filas[0])
  if (errEnc.length > 0) return { error: errEnc.join('; '), ...vacio }

  const salida: FilaMapeada[] = []
  let omitidas = 0
  for (let r = 1; r < filas.length; r++) {
    const fila = filas[r]
    if (fila.every((x) => x.trim() === '')) continue
    const celda = (c: Columna): string | undefined => {
      const i = mapa[c]
      const v = i === undefined ? '' : desneutralizar((fila[i] ?? '').trim())
      return v === '' ? undefined : v
    }
    if ((['numero_documento', 'razon_social', 'nombres'] as const).some((c) => celda(c)?.startsWith(PREFIJO_EJEMPLO))) {
      omitidas++
      continue
    }

    const errores: string[] = []
    const datos: FilaRpc = { fila: r + 1 }
    for (const c of TEXTOS) {
      const v = celda(c)
      if (v !== undefined) datos[c] = v
    }

    const tipoTxt = celda('tipo_documento')
    const numero = celda('numero_documento')
    const tipo = tipoTxt === undefined ? null : leerTipo(tipoTxt)
    if (tipoTxt === undefined) errores.push('Falta el tipo de documento')
    else if (!tipo) errores.push(`Tipo de documento desconocido: ${tipoTxt}`)
    else datos.tipo_documento = tipo
    if (numero === undefined) errores.push('Falta el número de documento')
    else datos.numero_documento = numero

    const dv = celda('digito_verificacion')
    if (dv !== undefined) {
      if (/^[0-9]$/.test(dv)) datos.digito_verificacion = dv
      else errores.push(`DV no válido (una cifra): ${dv}`)
    }

    const nat = celda('naturaleza')
    if (nat !== undefined) {
      const n = normalizar(nat).replace(/^persona /, '')
      if (n === 'natural' || n === 'juridica') datos.naturaleza = n
      else errores.push(`Naturaleza no válida (natural o jurídica): ${nat}`)
    } else {
      const conRazon = datos.razon_social !== undefined
      const conNombres = datos.nombres !== undefined
      if (conRazon === conNombres) errores.push('Falta la naturaleza: pon la razón social o los nombres, no los dos')
      else datos.naturaleza = conRazon ? 'juridica' : 'natural'
    }

    const iva = celda('responsable_iva')
    if (iva !== undefined && normalizar(iva) !== 'sin dato') {
      const b = leerBooleano(iva)
      if (b === null) errores.push(`${ENCABEZADOS.responsable_iva}: escribe sí, no o sin dato (${iva})`)
      else datos.responsable_iva = b
    }
    for (const c of ['regimen_simple', 'gran_contribuyente', 'autorretenedor', 'archivado'] as const) {
      const v = celda(c)
      if (v === undefined) continue
      const b = leerBooleano(v)
      if (b === null) errores.push(`${ENCABEZADOS[c]}: escribe sí o no (${v})`)
      else datos[c] = b
    }

    for (const rol of ['cliente', 'proveedor'] as const) {
      const marca = celda(rol)
      const plazo = celda(`plazo_${rol}`)
      const moneda = celda(`moneda_${rol}`)?.toUpperCase()
      const b = marca === undefined ? null : leerBooleano(marca)
      if (marca !== undefined && b === null) errores.push(`${ENCABEZADOS[rol]}: escribe sí o no (${marca})`)
      if (!b) {
        if (plazo !== undefined || moneda !== undefined) errores.push(`Hay plazo o moneda de ${rol} sin marcar ${ENCABEZADOS[rol]}`)
        continue
      }
      const d: DatosRol = {}
      if (plazo !== undefined) {
        const p = leerPlazo(plazo)
        if (p.ok && p.dias !== null) d.condicion_pago_dias = p.dias
        else errores.push(`${ENCABEZADOS[`plazo_${rol}`]}: de 0 a 365 días (${plazo})`)
      }
      if (moneda !== undefined) {
        if (esCodigoMoneda(moneda)) d.moneda = moneda
        else errores.push(`${ENCABEZADOS[`moneda_${rol}`]}: tres letras (${moneda})`)
      }
      datos.roles = { ...datos.roles, [rol]: d }
    }

    const original = [tipoTxt, numero].filter(Boolean).join(' ')
    let documento: string | null = null
    if (tipo && numero !== undefined) {
      const n = leerDocumento(tipo, numero).numero
      documento = formatearDocumento(tipo, n, tipo === 'nit' ? calcularDv(n) : null)
    }
    salida.push({ fila: r + 1, original, documento, errores, datos })
  }
  marcarRepetidos(salida)
  return { error: null, filas: salida, omitidas }
}

/** El mismo tipo y número normalizado en varias filas del archivo. */
export function marcarRepetidos(filas: FilaMapeada[]): void {
  const grupos = new Map<string, FilaMapeada[]>()
  for (const f of filas) {
    const { tipo_documento: tipo, numero_documento: numero } = f.datos
    if (!tipo || numero === undefined) continue
    const clave = `${tipo}:${leerDocumento(tipo, numero).numero}`
    grupos.set(clave, [...(grupos.get(clave) ?? []), f])
  }
  for (const g of grupos.values()) {
    if (g.length < 2) continue
    const msg = `Documento repetido en las filas ${g.map((f) => f.fila).join(', ')}`
    for (const f of g) f.errores.push(msg)
  }
}

// ---------- Resultado ----------

export type Accion = 'crear' | 'actualizar' | 'sin_cambio' | 'error'

export type FilaResultado = { fila: number; accion: Accion; errores: string[]; avisos: string[] }

const AVISOS: Record<string, string> = {
  terceros_mismo_numero: 'El número ya existe con otro tipo de documento',
  terceros_dv_pegado: '¿El número trae el DV pegado?',
}

type Detalle = { pista?: unknown; mensaje?: unknown }

/** Lee la respuesta de terceros_importar sin confiar en su forma. */
export function leerRespuesta(data: unknown): FilaResultado[] {
  const d = (typeof data === 'object' && data !== null ? data : {}) as { filas?: unknown }
  if (!Array.isArray(d.filas)) throw new Error('respuesta_importar')
  return d.filas.map((x: unknown) => {
    const f = (typeof x === 'object' && x !== null ? x : {}) as Record<string, unknown>
    const accion = (['crear', 'actualizar', 'sin_cambio', 'error'] as const).find((a) => a === f.accion) ?? 'error'
    const lista = (v: unknown) => (Array.isArray(v) ? v.map((e) => (e ?? {}) as Detalle) : [])
    return {
      fila: Number(f.fila),
      accion,
      errores: lista(f.errores).map(errorDeFila),
      avisos: lista(f.avisos).map((a) => AVISOS[String(a.pista)] ?? String(a.mensaje ?? a.pista)),
    }
  })
}

/** Resultado por fila del archivo: los errores del navegador y lo que dijo la base. */
export function combinar(mapeadas: FilaMapeada[], base: FilaResultado[]): FilaResultado[] {
  const porFila = new Map(base.map((f) => [f.fila, f]))
  return mapeadas.map((m) => {
    if (m.errores.length > 0) return { fila: m.fila, accion: 'error', errores: m.errores, avisos: [] }
    return porFila.get(m.fila) ?? { fila: m.fila, accion: 'error', errores: ['No se procesó'], avisos: [] }
  })
}

export function contar(filas: FilaResultado[]): Record<Accion, number> {
  const c = { crear: 0, actualizar: 0, sin_cambio: 0, error: 0 }
  for (const f of filas) c[f.accion]++
  return c
}

/** Avisos con el documento como venía y como queda. */
export function lineasAvisos(mapeadas: FilaMapeada[], previa: FilaResultado[]): string[] {
  const orig = new Map(mapeadas.map((m) => [m.fila, m]))
  return previa.flatMap((p) => {
    const m = orig.get(p.fila)
    return p.avisos.map((a) => `Fila ${p.fila}: ${m?.original ?? ''} → ${m?.documento ?? '—'} · ${a}`)
  })
}

const ACCION: Record<Accion, string> = { crear: 'crear', actualizar: 'actualizar', sin_cambio: 'sin cambio', error: 'error' }

/** Filas del reporte CSV; una fila sin resultado final no se escribió. */
export function filasReporte(mapeadas: FilaMapeada[], previa: FilaResultado[], final: FilaResultado[]): string[][] {
  const fin = new Map(final.map((f) => [f.fila, f]))
  const orig = new Map(mapeadas.map((m) => [m.fila, m]))
  return [
    ['Fila', 'Documento en el archivo', 'Documento', 'Acción', 'Resultado', 'Avisos'],
    ...previa.map((p) => {
      const f = fin.get(p.fila)
      const r = f ?? p
      let resultado: string
      if (r.accion === 'error') resultado = r.errores.join('; ')
      else if (r.accion === 'sin_cambio') resultado = 'sin cambio'
      else resultado = f ? 'escrita' : 'no escrita'
      const m = orig.get(p.fila)
      return [String(p.fila), m?.original ?? '', m?.documento ?? '', ACCION[r.accion], resultado, r.avisos.join('; ')]
    }),
  ]
}
