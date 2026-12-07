// Mensajes en español para los errores de 25-terceros.sql, por pista o por
// nombre de restricción, nunca por el texto.

import { AltaDistinta, AltaSinConfirmar } from '../../../lib/altasErrores'

export class SinFilas extends Error {
  constructor() {
    super('sin_filas')
    this.name = 'SinFilas'
  }
}

/** La fila cambió desde que se leyó (edición concurrente, BL-09). */
export class Conflicto extends Error {
  constructor() {
    super('conflicto')
    this.name = 'Conflicto'
  }
}

export const PISTAS: Record<string, string> = {
  terceros_dv: 'El dígito de verificación no corresponde al NIT.',
  terceros_no_existe: 'El tercero no existe.',
  terceros_archivado: 'El tercero está archivado.',
  terceros_rol: 'El rol es cliente o proveedor.',
  terceros_importar: 'No tienes permiso para importar terceros.',
  terceros_importar_lote: 'Un lote admite hasta 500 filas.',
  terceros_importar_fila: 'La fila no tiene el formato esperado.',
  terceros_importar_documento: 'Falta el tipo o el número de documento.',
  terceros_exportar: 'No tienes permiso para exportar terceros.',
  terceros_exportar_tope: 'Más de 10 000 terceros: filtra la lista.',
  terceros_exportar_cambio: 'La lista cambió mientras se exportaba. Vuelve a intentarlo.',
}

export const RESTRICCIONES: Record<string, string> = {
  terceros_documento_unico: 'Ya existe un tercero con ese documento.',
  terceros_roles_pkey: 'Ya tiene ese rol.',
  terceros_tipo_documento_check: 'El tipo de documento no es válido.',
  terceros_naturaleza_check: 'La naturaleza es natural o jurídica.',
  terceros_numero_check: 'El número no tiene la forma de ese tipo de documento.',
  terceros_tipo_naturaleza_check: 'Una persona jurídica se identifica con NIT o NIT de otro país.',
  terceros_nombre_check: 'Una persona jurídica lleva razón social; una natural, nombres.',
  terceros_dv_check: 'El dígito de verificación no corresponde al NIT.',
  terceros_dv_presente_check: 'Solo el NIT lleva dígito de verificación.',
  terceros_razon_social_check: 'La razón social admite hasta 200 caracteres.',
  terceros_nombres_check: 'Los nombres admiten hasta 100 caracteres.',
  terceros_apellidos_check: 'Los apellidos admiten hasta 100 caracteres.',
  terceros_nombre_comercial_check: 'El nombre comercial admite hasta 200 caracteres.',
  terceros_email_check: 'El correo no es válido.',
  terceros_telefono_check: 'El teléfono admite hasta 40 caracteres.',
  terceros_direccion_check: 'La dirección admite hasta 300 caracteres.',
  terceros_municipio_check: 'El municipio admite hasta 120 caracteres.',
  terceros_codigo_municipio_check: 'El código de municipio son cinco cifras.',
  terceros_pais_check: 'El país va en dos letras.',
  terceros_notas_check: 'Las notas admiten hasta 2000 caracteres.',
  terceros_contactos_nombre_check: 'El nombre admite entre 1 y 200 caracteres.',
  terceros_contactos_cargo_check: 'El cargo admite hasta 120 caracteres.',
  terceros_contactos_email_check: 'El correo no es válido.',
  terceros_contactos_telefono_check: 'El teléfono admite hasta 40 caracteres.',
  terceros_contactos_notas_check: 'Las notas admiten hasta 1000 caracteres.',
  terceros_roles_condicion_pago_dias_check: 'La condición de pago va de 0 a 365 días.',
  codigo_moneda_check: 'La moneda va en tres letras mayúsculas.',
}

type ErrorPg = { code?: unknown; hint?: unknown; message?: unknown; details?: unknown }

const comoError = (err: unknown) => (typeof err === 'object' && err !== null ? err : {}) as ErrorPg

/** Nombre de la restricción que nombra el mensaje de Postgres. */
export function restriccionDe(err: unknown): string | null {
  const e = comoError(err)
  for (const t of [e.message, e.details]) {
    if (typeof t !== 'string') continue
    const nombre = (t.match(/[a-z_]+_(?:check|unico|pkey)(?![a-z_])/g) ?? []).find((n) => RESTRICCIONES[n])
    if (nombre) return nombre
  }
  return null
}

/** `borrando`: un 23503 es una referencia de un documento que impide borrar. */
export function traducirError(err: unknown, opciones: { borrando?: boolean } = {}): string {
  if (err instanceof AltaDistinta || err instanceof AltaSinConfirmar) return err.message
  if (err instanceof SinFilas) return 'No se guardó nada: no tienes permiso o el registro ya no existe.'
  if (err instanceof Conflicto) return 'Otra persona cambió este tercero. Recarga para ver sus cambios.'
  const e = comoError(err)
  const code = typeof e.code === 'string' ? e.code : ''
  const hint = typeof e.hint === 'string' ? e.hint : ''
  if (PISTAS[hint]) return PISTAS[hint]
  const restriccion = restriccionDe(err)
  if (restriccion) return RESTRICCIONES[restriccion]
  switch (code) {
    case '23505':
      return 'El registro ya existe.'
    case '23503':
      return opciones.borrando ? 'No se puede borrar porque está en uso; archívalo.' : 'El registro relacionado ya no existe.'
    case '23502':
      return 'Falta un dato obligatorio.'
    case '23514':
      return 'Algún dato no cumple el formato esperado.'
    case '42501':
      return 'No tienes permiso para esta acción.'
    case '22P02':
    case '22023':
    case '22003':
      return 'Algún dato no es válido.'
    case 'PGRST116':
      return 'El registro no existe o no tienes acceso.'
    case '40P01':
      return 'Otra importación escribía lo mismo a la vez; vuelve a importar esta fila.'
    default:
      return 'No se pudo completar la operación.'
  }
}

/** Mensaje de un error de fila de terceros_importar ({pista, mensaje}). */
export function errorDeFila(e: { pista?: unknown; mensaje?: unknown }): string {
  const pista = typeof e.pista === 'string' ? e.pista : ''
  if (pista === 'terceros_importar_repetido' && typeof e.mensaje === 'string') return e.mensaje.replace(/^repetido/, 'Repetido')
  return PISTAS[pista] ?? RESTRICCIONES[pista] ?? traducirError({ code: pista })
}
