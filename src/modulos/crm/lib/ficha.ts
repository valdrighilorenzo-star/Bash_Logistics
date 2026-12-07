import { traducirError } from './datos'

export const CUENTA_NO_EXISTE = 'Esa cuenta no existe.'
export const CONTACTO_NO_EXISTE = 'Ese contacto no existe.'

const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

/** Sin forma de uuid no existe: no se pregunta a la base. */
export function errorIdFicha(id: string, noExiste: string): string | null {
  return RE_UUID.test(id) ? null : noExiste
}

/** La base no devolvió la fila (PGRST116) es «no existe». */
export function errorLecturaFicha(err: unknown, noExiste: string): string {
  const code = typeof err === 'object' && err !== null ? (err as { code?: unknown }).code : undefined
  return code === 'PGRST116' ? noExiste : traducirError(err)
}
