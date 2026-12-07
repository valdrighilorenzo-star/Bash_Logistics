import { AltaDistinta, AltaSinConfirmar } from './altasErrores'
import { supabase } from './supabase'

// Altas idempotentes: el formulario genera el id una vez por apertura. Si la
// respuesta de un alta se pierde y se reintenta, la llave primaria rechaza el
// duplicado y se devuelve la fila ya creada.

/** 23505 de la llave primaria de la tabla, no de otra restricción única. */
export function esLlaveRepetida(error: unknown, tabla: string): boolean {
  const e = (typeof error === 'object' && error !== null ? error : {}) as Record<string, unknown>
  const nombre = new RegExp(`(?<![A-Za-z0-9_])${tabla}_pkey(?![A-Za-z0-9_])`)
  return e.code === '23505' && [e.message, e.details, e.hint].some((t) => typeof t === 'string' && nombre.test(t))
}

/** Fila que devolvió un insert sin error. */
export function filaInsertada<T>(data: T[] | null): T {
  const fila = data?.[0]
  if (!fila) throw new AltaSinConfirmar()
  return fila
}

/** Por columna: si lo guardado equivale a lo enviado cuando la base lo transforma. */
export type Equivalencias = Record<string, (enviado: unknown, guardado: unknown) => boolean>

function mismoValor(a: unknown, b: unknown): boolean {
  if (a === b) return true
  if (typeof a !== 'object' || typeof b !== 'object' || a === null || b === null) return false
  const x = a as Record<string, unknown>
  const y = b as Record<string, unknown>
  return [...new Set([...Object.keys(x), ...Object.keys(y)])].every((k) => mismoValor(x[k], y[k]))
}

/**
 * Ante el error de un alta: devuelve la fila si es un reintento del mismo
 * usuario con los mismos datos; si los datos cambiaron lanza AltaDistinta y en
 * cualquier otro caso, el error original.
 */
export async function filaYaCreada<T>(
  error: unknown,
  tabla: string,
  id: string,
  enviados: object,
  equivalencias: Equivalencias = {},
): Promise<T> {
  if (!esLlaveRepetida(error, tabla)) throw error
  const { data, error: errLeer } = await supabase.from(tabla).select('*').eq('id', id).maybeSingle()
  if (errLeer) throw errLeer
  const { data: sesion } = await supabase.auth.getSession()
  const usuario = sesion.session?.user.id
  if (!data || !usuario || data.created_by !== usuario) throw error
  const iguales = Object.entries(enviados).every(([k, v]) => (equivalencias[k] ?? mismoValor)(v, data[k]))
  if (!iguales) throw new AltaDistinta(id)
  return data as T
}
