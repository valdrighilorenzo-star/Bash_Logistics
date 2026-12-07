import { filaInsertada } from './altas'
import { AltaSinConfirmar } from './altasErrores'
import { supabase } from './supabase'

// Fecha de bloqueo del núcleo (09d-bloqueo.sql): historial de solo inserción;
// la vigente es la última fila. Mover la fecha, hacia delante o hacia atrás,
// es insertar otra fila con motivo, y solo un administrador puede.

export type Bloqueo = {
  id: number
  fecha: string
  motivo: string
  autor_id: string | null
  created_at: string
}

export type HistorialBloqueo = { lista: Bloqueo[]; nombres: Map<string, string> }

async function leerBloqueos(): Promise<Bloqueo[]> {
  const { data, error } = await supabase
    .from('bloqueos')
    .select('id, fecha, motivo, autor_id, created_at')
    .eq('ambito', 'global')
    .order('id', { ascending: false })
  if (error) throw error
  return (data ?? []) as Bloqueo[]
}

export async function leerHistorialBloqueo(): Promise<HistorialBloqueo> {
  const [lista, personas] = await Promise.all([leerBloqueos(), supabase.from('profiles').select('id, full_name')])
  if (personas.error) throw personas.error
  const filas = (personas.data ?? []) as { id: string; full_name: string | null }[]
  return { lista, nombres: new Map(filas.flatMap((p) => (p.full_name ? [[p.id, p.full_name] as const] : []))) }
}

/** Errores del formulario antes de escribir; la base vuelve a comprobarlo. */
export function validarCierre(fecha: string, motivo: string, hoy: string): { fecha?: string; motivo?: string } {
  const errores: { fecha?: string; motivo?: string } = {}
  if (!fecha) errores.fecha = 'Falta la fecha.'
  else if (fecha > hoy) errores.fecha = 'La fecha de bloqueo no puede ser futura.'
  const largo = motivo.trim().length
  if (largo < 3 || largo > 300) errores.motivo = 'Escribe un motivo de 3 a 300 caracteres.'
  return errores
}

/**
 * La tabla numera sus filas, así que el reintento de un guardado cuya
 * respuesta se perdió se reconoce por la vigente: mismo autor, fecha y motivo.
 */
export async function moverBloqueo(fecha: string, motivo: string): Promise<void> {
  const [vigente] = await leerBloqueos()
  const { data: sesion } = await supabase.auth.getSession()
  if (vigente && vigente.fecha === fecha && vigente.motivo === motivo && vigente.autor_id === sesion.session?.user.id) return
  const { data, error } = await supabase.from('bloqueos').insert({ fecha, motivo }).select('id')
  if (error) throw error
  filaInsertada(data)
}

export function errorBloqueo(err: unknown): string {
  if (err instanceof AltaSinConfirmar) return err.message
  const e = (typeof err === 'object' && err !== null ? err : {}) as { code?: unknown; hint?: unknown }
  if (e.hint === 'bloqueo_futuro') return 'La fecha de bloqueo no puede ser futura.'
  if (e.code === '42501') return 'Solo un administrador mueve la fecha de bloqueo.'
  if (e.code === '23514') return 'Escribe un motivo de 3 a 300 caracteres.'
  return 'No se pudo completar la operación.'
}
