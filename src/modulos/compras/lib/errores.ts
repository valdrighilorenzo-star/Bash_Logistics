// Mensajes en español para los errores de la base, por pista (las de
// 29-compras.sql y las de lo que llama: Existencias, Terceros y Productos),
// nunca por el texto. Una pista sin punto final admite la lista de productos.

import { codigosSenalados, PISTAS as PISTAS_EXISTENCIAS, pistaDe, traducirError as traducirComun } from '../../inventario/lib/errores'
import { AltaDistinta, AltaSinConfirmar } from '../../../lib/altasErrores'
import { Conflicto, SinFilas } from '../../productos/lib/errores'

export { Conflicto, SinFilas, codigosSenalados, pistaDe }

export const CAMBIADA = 'Otra persona cambió esta orden. Recarga para ver sus cambios.'
export const RECEPCION_CAMBIADA = 'Otra persona cambió esta recepción. Recarga para ver sus cambios.'

export const PISTAS: Record<string, string> = {
  compras_sin_permiso: 'No tienes permiso para esta acción de compras.',
  compras_version_cambio: CAMBIADA,
  compras_motivo: 'Escribe un motivo de 3 a 300 caracteres.',
  compras_fecha_futura: 'La fecha no puede ser posterior a hoy.',
  compras_fecha_orden: 'La recepción no puede tener fecha anterior a la de la orden.',
  compras_sin_lineas: 'El documento no tiene líneas.',
  compras_lineas_tope: 'Un documento lleva como mucho 500 líneas.',
  compras_sin_precio: 'Falta el precio',
  compras_producto_archivado: 'Hay productos archivados',
  compras_no_comprable: 'Hay productos que no se compran',
  compras_tercero_archivado: 'El proveedor está archivado.',
  compras_moneda: 'La orden está en una moneda distinta de la base. Anúlala y duplícala.',
  compras_autoaprobacion: 'Otro aprobador debe aprobar esta orden.',
  compras_orden_con_recepciones: 'La orden tiene recepciones publicadas; anúlalas antes.',
  compras_orden_cerrada: 'La orden está cerrada; su recepción ya no se anula.',
  compras_orden_no_recibe: 'La orden no está aprobada ni recibida en parte.',
  compras_linea_ajena: 'Hay líneas que no son de esta orden',
  compras_linea_no_existe: 'La línea de la orden ya no existe.',
  compras_unidad_recepcion: 'Se recibe en la unidad de la orden o en la unidad base',
  compras_sobre_recepcion: 'Se recibiría más de lo pedido',
  compras_puente_pendiente: 'Falta el puente con Existencias; pídelo a quien instala.',
  compras_bodega_sin_puente: 'Falta el puente con Existencias; pídelo a quien instala.',
  compras_sin_permiso_existencias: 'Falta ver Existencias y publicar sus documentos.',
  compras_existencias_inactivo: 'La recepción movió existencias y Existencias no está activo.',
  compras_sin_bodega: 'Elige la bodega donde entra la mercancía.',
  compras_ocupado: 'Otra persona está trabajando sobre esta orden; inténtalo de nuevo.',
  compras_no_borrador: 'El documento ya no está en borrador. Recarga para verlo.',
  compras_cantidad: 'La cantidad tiene que ser mayor que cero.',
  compras_decimales: 'La cantidad tiene más decimales de los que admite la unidad.',
  compras_decimales_base: 'La cantidad en la unidad base tiene más decimales de los que admite.',
  compras_vencimiento: 'El vencimiento va con un lote.',
  terceros_no_existe: 'El proveedor no existe.',
  terceros_archivado: 'El proveedor está archivado.',
  productos_impuesto_archivado: 'La clase de impuesto está archivada.',
  productos_impuesto_no_existe: 'La clase de impuesto no existe.',
  productos_unidad_archivada: 'La unidad está archivada.',
}

type ErrorPg = { code?: unknown; hint?: unknown; message?: unknown }
const codigo = (e: unknown) => String((e as ErrorPg | null)?.code ?? '')

/** El documento cambió desde que se leyó: hay que recargarlo. */
export function esConflicto(err: unknown): boolean {
  if (err instanceof Conflicto) return true
  const pista = pistaDe(err)
  if (pista === 'compras_version_cambio' || pista === 'estados_conflicto' || pista === 'compras_no_borrador') return true
  // Existencias tiene su propio 40001 (conteo desactualizado), siempre con pista
  return !pista && codigo(err) === '40001'
}

export type Documento = 'orden' | 'recepcion'

export function traducirError(err: unknown, opciones: { documento?: Documento; codigos?: string[]; borrando?: boolean } = {}): string {
  const cambiado = opciones.documento === 'recepcion' ? RECEPCION_CAMBIADA : CAMBIADA
  if (err instanceof AltaDistinta || err instanceof AltaSinConfirmar) return err.message
  if (err instanceof Conflicto) return cambiado
  if (err instanceof SinFilas) return traducirComun(err)
  const pista = pistaDe(err)
  if (pista === 'estados_conflicto' || pista === 'compras_version_cambio') return cambiado
  const conocida = PISTAS[pista] ?? PISTAS_EXISTENCIAS[pista]
  if (conocida) {
    if (conocida.endsWith('.')) return conocida
    const senalados = codigosSenalados(err, opciones.codigos ?? [])
    return senalados.length ? `${conocida}: ${senalados.join(', ')}.` : `${conocida}.`
  }
  switch (codigo(err)) {
    case '40001':
      return cambiado
    case '40P01':
    case '55P03':
      return PISTAS.compras_ocupado
    default:
      return traducirComun(err, { borrando: opciones.borrando })
  }
}

/** Campo de la cabecera al que se refiere un error. */
export function campoDeCabecera(err: unknown): 'fecha' | 'proveedor' | 'bodega' | null {
  const pista = pistaDe(err)
  if (pista === 'bloqueo_periodo' || pista === 'compras_fecha_futura' || pista === 'compras_fecha_orden') return 'fecha'
  if (pista === 'terceros_archivado' || pista === 'terceros_no_existe') return 'proveedor'
  if (pista === 'compras_bodega_sin_puente') return 'bodega'
  return null
}
