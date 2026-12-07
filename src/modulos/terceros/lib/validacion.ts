import type { Equivalencias } from '../../../lib/altas'
import { calcularDv, esNumerico, leerDocumento, numeroValido, posibleDvPegado, separarNitFusionado, TIPOS_DOCUMENTO, type TipoDocumento } from '../../../lib/documento'
import type { Naturaleza, Tercero } from './tipos'

// Formularios de Terceros. Normaliza como terceros_preparar para que lo
// enviado sea lo que la base guarda.

export type EstadoTercero = {
  naturaleza: Naturaleza
  tipo_documento: TipoDocumento
  numero: string
  razon_social: string
  nombres: string
  apellidos: string
  nombre_comercial: string
  email: string
  telefono: string
  direccion: string
  municipio: string
  codigo_municipio: string
  pais: string
  responsable_iva: '' | 'si' | 'no'
  regimen_simple: boolean
  gran_contribuyente: boolean
  autorretenedor: boolean
  notas: string
}

export type DatosTercero = Omit<Tercero, 'id' | 'nombre' | 'archivado_en' | 'created_by' | 'updated_by' | 'created_at' | 'updated_at'>

/** Una persona jurídica solo se identifica con NIT o NIT de otro país. */
export const tiposDe = (n: Naturaleza) => TIPOS_DOCUMENTO.filter((t) => n === 'natural' || t.clave === 'nit' || t.clave === 'nit_ext')

export function estadoInicial(t: Tercero | null, pais: string): EstadoTercero {
  return {
    naturaleza: t?.naturaleza ?? 'juridica',
    tipo_documento: t?.tipo_documento ?? 'nit',
    numero: t?.numero_documento ?? '',
    razon_social: t?.razon_social ?? '',
    nombres: t?.nombres ?? '',
    apellidos: t?.apellidos ?? '',
    nombre_comercial: t?.nombre_comercial ?? '',
    email: t?.email ?? '',
    telefono: t?.telefono ?? '',
    direccion: t?.direccion ?? '',
    municipio: t?.municipio ?? '',
    codigo_municipio: t?.codigo_municipio ?? '',
    pais: t?.pais ?? pais,
    responsable_iva: t?.responsable_iva === true ? 'si' : t?.responsable_iva === false ? 'no' : '',
    regimen_simple: t?.regimen_simple ?? false,
    gran_contribuyente: t?.gran_contribuyente ?? false,
    autorretenedor: t?.autorretenedor ?? false,
    notas: t?.notas ?? '',
  }
}

export type RevisionNumero = {
  numero: string
  dv: number | null
  error: string | null
  /** Sugerencia de separar un DV pegado; nunca se separa sola. */
  pegado: { numero: string; dv: number } | null
}

export function revisarNumero(tipo: TipoDocumento, texto: string): RevisionNumero {
  const { numero, dv: escrito } = leerDocumento(tipo, texto)
  const dv = tipo === 'nit' ? calcularDv(numero) : null
  let error: string | null = null
  if (!numero) error = 'Escribe el número.'
  else if (!numeroValido(tipo, numero)) error = esNumerico(tipo) ? 'Solo cifras, de 3 a 15, sin cero a la izquierda.' : 'De 3 a 20 letras o cifras.'
  else if (escrito !== null && escrito !== dv) error = 'El dígito de verificación no corresponde al NIT.'
  return { numero, dv, error, pegado: posibleDvPegado(tipo, texto) ? separarNitFusionado(texto) : null }
}

const unEspacio = (s: string) => s.replace(/\s+/g, ' ').trim() || null
const recortado = (s: string) => s.trim() || null
// La misma forma que terceros_email_check
const RE_CORREO = /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/
export const errorCorreo = (s: string) => (s.trim() && !RE_CORREO.test(s.trim()) ? 'El correo no es válido.' : null)

export type CampoTercero = 'numero' | 'razon_social' | 'nombres' | 'email' | 'codigo_municipio' | 'pais'

export function validarTercero(f: EstadoTercero): { ok: true; datos: DatosTercero } | { ok: false; errores: Partial<Record<CampoTercero, string>> } {
  const errores: Partial<Record<CampoTercero, string>> = {}
  const juridica = f.naturaleza === 'juridica'
  const doc = revisarNumero(f.tipo_documento, f.numero)
  if (doc.error) errores.numero = doc.error
  if (juridica && !unEspacio(f.razon_social)) errores.razon_social = 'Escribe la razón social.'
  if (!juridica && !unEspacio(f.nombres)) errores.nombres = 'Escribe los nombres.'
  const correo = errorCorreo(f.email)
  if (correo) errores.email = correo
  if (f.codigo_municipio.trim() && !/^[0-9]{5}$/.test(f.codigo_municipio.trim())) errores.codigo_municipio = 'Son cinco cifras.'
  if (!/^[A-Z]{2}$/.test(f.pais)) errores.pais = 'Elige el país.'
  if (Object.keys(errores).length > 0) return { ok: false, errores }
  return {
    ok: true,
    datos: {
      naturaleza: f.naturaleza,
      tipo_documento: f.tipo_documento,
      numero_documento: doc.numero,
      digito_verificacion: doc.dv,
      razon_social: juridica ? unEspacio(f.razon_social) : null,
      nombres: juridica ? null : unEspacio(f.nombres),
      apellidos: juridica ? null : unEspacio(f.apellidos),
      nombre_comercial: unEspacio(f.nombre_comercial),
      responsable_iva: f.responsable_iva === '' ? null : f.responsable_iva === 'si',
      regimen_simple: f.regimen_simple,
      gran_contribuyente: f.gran_contribuyente,
      autorretenedor: f.autorretenedor,
      email: recortado(f.email)?.toLowerCase() ?? null,
      telefono: recortado(f.telefono),
      direccion: recortado(f.direccion),
      municipio: recortado(f.municipio),
      codigo_municipio: recortado(f.codigo_municipio),
      pais: f.pais,
      notas: recortado(f.notas),
    },
  }
}

/** Solo las columnas que cambian. */
export function cambiosTercero(t: Tercero, d: DatosTercero): Partial<DatosTercero> {
  return Object.fromEntries(Object.entries(d).filter(([k, v]) => t[k as keyof DatosTercero] !== v)) as Partial<DatosTercero>
}

// Alta idempotente: lo que la base transforma al guardar (5.3)
const texto = (v: unknown) => (typeof v === 'string' ? unEspacio(v) : null)

export function equivalencias(enviados: DatosTercero, paisInstalacion: string): Equivalencias {
  const mismoNombre = (a: unknown, b: unknown) => texto(a) === texto(b)
  return {
    numero_documento: (a, b) => leerDocumento(enviados.tipo_documento, String(a)).numero === b,
    digito_verificacion: (a, b) => (a ?? (enviados.tipo_documento === 'nit' ? calcularDv(leerDocumento('nit', enviados.numero_documento).numero) : null)) === b,
    email: (a, b) => (typeof a === 'string' ? a.trim().toLowerCase() : null) === (b ?? null),
    pais: (a, b) => (a || paisInstalacion) === b,
    razon_social: mismoNombre,
    nombres: mismoNombre,
    apellidos: mismoNombre,
    nombre_comercial: mismoNombre,
  }
}

// ---------- Roles ----------

/** Vacío es sin dato; 0 es contado. */
export function leerPlazo(s: string): { ok: true; dias: number | null } | { ok: false } {
  const t = s.trim()
  if (!t) return { ok: true, dias: null }
  return /^[0-9]{1,3}$/.test(t) && Number(t) <= 365 ? { ok: true, dias: Number(t) } : { ok: false }
}

// ---------- Contactos ----------

export type EstadoContacto = { nombre: string; cargo: string; email: string; telefono: string; notas: string }

export type DatosContacto = { nombre: string; cargo: string | null; email: string | null; telefono: string | null; notas: string | null }

export function datosContacto(f: EstadoContacto): DatosContacto {
  return {
    nombre: unEspacio(f.nombre) ?? '',
    cargo: recortado(f.cargo),
    email: recortado(f.email)?.toLowerCase() ?? null,
    telefono: recortado(f.telefono),
    notas: recortado(f.notas),
  }
}
