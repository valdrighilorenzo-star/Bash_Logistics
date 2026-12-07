// Mensajes en español para los errores de la base, por código y pista (las que
// emiten 24-inventario.sql, 09c y 09d), nunca por el texto. Una pista sin
// punto final admite la lista de productos que causaron el error.

import { AltaDistinta, AltaSinConfirmar } from '../../../lib/altasErrores'
import { Conflicto, ListaCambiada, SinFilas } from '../../productos/lib/errores'

export { Conflicto, ListaCambiada, SinFilas }

export const CAMBIADO = 'Otra persona cambió este documento. Recarga para ver sus cambios.'

export const PISTAS: Record<string, string> = {
  inventario_sin_permiso: 'No tienes permiso para esta acción de existencias.',
  inventario_importar: 'No tienes permiso para importar saldos iniciales.',
  inventario_importar_lote: 'La importación supera las líneas que admite un documento.',
  inventario_bodega_sistema: 'Las ubicaciones del sistema no se cambian.',
  inventario_bodega_con_existencias: 'La bodega no se archiva mientras tenga existencias.',
  inventario_bodega_virtual: 'Elige una bodega propia.',
  inventario_bodega_archivada: 'La bodega está archivada.',
  inventario_no_borrador: 'El documento ya no está en borrador. Recarga para verlo.',
  inventario_servicio: 'Un servicio no mueve existencias.',
  inventario_cantidad: 'La cantidad tiene que ser mayor que cero; en un conteo, cero o más.',
  inventario_decimales: 'La cantidad tiene más decimales de los que admite la unidad.',
  inventario_sin_seguimiento: 'El producto no lleva lote ni serie.',
  inventario_lote_requerido: 'Falta el lote o la serie.',
  inventario_serie_unitaria: 'Una serie es una sola unidad.',
  inventario_vencimiento: 'El vencimiento solo va en entradas y conteos.',
  inventario_costo_tipo: 'Solo las entradas y los conteos llevan costo.',
  inventario_costo_desactualizado: 'La unidad o el producto cambiaron después del costo; vuelve a escribirlo',
  inventario_sin_costo: 'Falta el costo',
  inventario_moneda: 'El costo va en la moneda de la instalación.',
  inventario_motivo: 'Escribe un motivo de 3 a 300 caracteres.',
  inventario_fecha_futura: 'La fecha no puede ser posterior a hoy.',
  inventario_sin_lineas: 'El documento no tiene líneas.',
  inventario_lineas_tope: 'El documento supera las líneas que se pueden publicar; repártelo en varios.',
  inventario_producto_archivado: 'Hay productos archivados',
  inventario_conteo_sin_contar: 'Quedan líneas sin contar.',
  inventario_conteo_desactualizado: 'El saldo cambió después de contar; actualiza los saldos del conteo',
  inventario_lote_no_existe: 'El lote o la serie no existe',
  inventario_lote_vencimiento: 'El lote ya existe con otro vencimiento',
  inventario_sin_existencias: 'No hay existencias suficientes',
  inventario_serie_repetida: 'La serie ya está en existencia',
  inventario_ocupado: 'Otro documento está moviendo estos productos; inténtalo de nuevo.',
  inventario_con_existencias: 'El producto no se archiva mientras tenga existencias.',
  inventario_seguimiento_fijo: 'El seguimiento no cambia: el producto ya tiene movimientos.',
  inventario_tipo_fijo: 'El tipo no cambia: el producto ya tiene movimientos.',
  inventario_libro_inmutable: 'Un movimiento no se cambia: se corrige anulando el documento.',
  estados_conflicto: CAMBIADO,
  estados_borrado: 'Solo se borra un borrador.',
  productos_archivado: 'El producto está archivado.',
  productos_unidad_sin_conversion: 'El producto no tiene conversión a esa unidad.',
  productos_no_existe: 'El producto no existe.',
}

type ErrorPg = { code?: unknown; hint?: unknown; message?: unknown; details?: unknown }

const como = (err: unknown) => (typeof err === 'object' && err !== null ? err : {}) as ErrorPg
const texto = (v: unknown) => (typeof v === 'string' ? v : '')

export const pistaDe = (err: unknown): string => texto(como(err).hint)

/** El documento cambió desde que se leyó: hay que recargarlo. */
export function esConflicto(err: unknown): boolean {
  if (err instanceof Conflicto) return true
  const pista = pistaDe(err)
  // El conteo desactualizado también es 40001, pero se resuelve con Actualizar saldos
  if (!pista) return texto(como(err).code) === '40001'
  return pista === 'estados_conflicto' || pista === 'inventario_no_borrador'
}

/** Códigos de producto del documento que el error nombra. */
export function codigosSenalados(err: unknown, codigos: string[]): string[] {
  const e = como(err)
  const donde = `${texto(e.message)} ${texto(e.details)}`
  return [...new Set(codigos)].filter((c) => {
    const escapado = c.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    return new RegExp(`(?<![A-Za-z0-9._/-])${escapado}(?![A-Za-z0-9_/-])`).test(donde)
  })
}

export type Entidad = 'bodega' | 'documento' | 'nivel'

const DUPLICADO: Record<Entidad, string> = {
  bodega: 'Ya existe una bodega con ese código o ese nombre.',
  documento: 'El documento ya existe.',
  nivel: 'Ese nivel ya existe; recarga.',
}

/** `codigos` son los productos del documento, para decir cuáles causaron el error. */
export function traducirError(err: unknown, opciones: { entidad?: Entidad; borrando?: boolean; codigos?: string[] } = {}): string {
  if (err instanceof AltaDistinta || err instanceof AltaSinConfirmar) return err.message
  if (err instanceof SinFilas) return 'No se guardó nada: no tienes permiso o el registro ya no existe.'
  if (err instanceof Conflicto) return CAMBIADO
  if (err instanceof ListaCambiada) return 'La lista cambió mientras se exportaba. Vuelve a intentarlo.'
  const pista = pistaDe(err)
  const code = texto(como(err).code)
  if (pista === 'bloqueo_periodo') {
    const hasta = /\d{4}-\d{2}-\d{2}/.exec(texto(como(err).message))?.[0]
    return hasta ? `El periodo está cerrado hasta el ${hasta}.` : 'El periodo está cerrado en esa fecha.'
  }
  const conocida = PISTAS[pista]
  if (conocida) {
    if (conocida.endsWith('.')) return conocida
    const senalados = codigosSenalados(err, opciones.codigos ?? [])
    return senalados.length ? `${conocida}: ${senalados.join(', ')}.` : `${conocida}.`
  }
  switch (code) {
    case '23505':
      return opciones.entidad ? DUPLICADO[opciones.entidad] : 'El registro ya existe.'
    case '23503':
      return opciones.borrando ? 'No se puede borrar porque está en uso.' : 'El registro relacionado ya no existe.'
    case '23502':
      return 'Falta un dato obligatorio.'
    case '23514':
      return 'Algún dato no cumple el formato esperado.'
    case '42501':
      return 'No tienes permiso para esta acción.'
    case '22P02':
    case '22023':
    case '22003':
    case '22007':
    case '22008':
      return 'Algún dato no es válido.'
    case '40001':
      return CAMBIADO
    case '40P01':
    case '55P03':
      return PISTAS.inventario_ocupado
    case 'PGRST116':
      return 'El registro no existe o no tienes acceso.'
    default:
      return 'No se pudo completar la operación.'
  }
}

/** Campo de la cabecera del documento al que se refiere un error. */
export function campoDeCabecera(err: unknown): 'fecha' | 'bodega_id' | null {
  const pista = pistaDe(err)
  if (pista === 'bloqueo_periodo' || pista === 'inventario_fecha_futura') return 'fecha'
  if (pista === 'inventario_bodega_virtual' || pista === 'inventario_bodega_archivada') return 'bodega_id'
  return null
}

/** Error de una fila de inventario_importar_conteo: texto o {pista, mensaje}. */
export function errorDeFila(e: unknown): string {
  if (typeof e === 'string') return e
  const f = (typeof e === 'object' && e !== null ? e : {}) as { pista?: unknown; mensaje?: unknown }
  const pista = texto(f.pista)
  if (PISTAS[pista]) return PISTAS[pista].replace(/([^.])$/, '$1.')
  // Sin pista conocida, la función manda el código SQL en su lugar
  if (/^[0-9][0-9A-Z]{4}$/.test(pista)) return traducirError({ code: pista })
  return texto(f.mensaje) || 'No se pudo procesar la fila.'
}
