// Filas de 29-compras.sql tal como las entrega la API. Los numeric llegan como
// número o como texto numérico.

import type { TipoDocumento } from '../../../lib/documento'

export type Numero = number | string

/** Tope de líneas por orden o recepción: el de compras_orden_cambiar. */
export const TOPE_LINEAS = 500

export type EstadoOrden = 'borrador' | 'por_aprobar' | 'aprobada' | 'recibida_parcial' | 'recibida' | 'cerrada' | 'anulada'
export type EstadoRecepcion = 'borrador' | 'publicada' | 'anulada'

export const ESTADOS_ORDEN: { valor: EstadoOrden; label: string }[] = [
  { valor: 'borrador', label: 'Borrador' },
  { valor: 'por_aprobar', label: 'Por aprobar' },
  { valor: 'aprobada', label: 'Aprobada' },
  { valor: 'recibida_parcial', label: 'Recibida en parte' },
  { valor: 'recibida', label: 'Recibida' },
  { valor: 'cerrada', label: 'Cerrada' },
  { valor: 'anulada', label: 'Anulada' },
]

export const ESTADOS_RECEPCION: { valor: EstadoRecepcion; label: string }[] = [
  { valor: 'borrador', label: 'Borrador' },
  { valor: 'publicada', label: 'Publicada' },
  { valor: 'anulada', label: 'Anulada' },
]

export const nombreEstadoOrden = (e: string) => ESTADOS_ORDEN.find((x) => x.valor === e)?.label ?? e
export const nombreEstadoRecepcion = (e: string) => ESTADOS_RECEPCION.find((x) => x.valor === e)?.label ?? e

export type Orden = {
  id: string
  estado: EstadoOrden
  numero: string | null
  fecha: string
  fecha_entrega: string | null
  tercero_id: string
  tercero_nombre: string
  tercero_tipo_documento: TipoDocumento
  tercero_numero_documento: string
  tercero_dv: number | null
  condicion_pago_dias: number | null
  referencia: string | null
  notas: string | null
  subtotal: Numero | null
  subtotal_moneda: string | null
  impuestos: Numero | null
  impuestos_moneda: string | null
  total: Numero | null
  total_moneda: string | null
  umbral_aprobacion: Numero | null
  umbral_aprobacion_moneda: string | null
  aprobacion: 'automatica' | 'aprobador' | 'autoaprobada' | null
  emitida_en: string | null
  emitida_por: string | null
  autores: string[] | null
  aprobada_en: string | null
  aprobada_por: string | null
  devuelta_en: string | null
  devuelta_por: string | null
  devolucion_motivo: string | null
  cerrada_en: string | null
  cerrada_por: string | null
  cierre_motivo: string | null
  anulada_en: string | null
  anulada_por: string | null
  anulacion_motivo: string | null
  updated_at: string
}

export type OrdenDeLista = Orden & { avance: Numero | null }

export type LineaOrden = {
  id: string
  orden_id: string
  orden: number
  producto_id: string
  producto_codigo: string
  producto_nombre: string
  unidad: string
  factor: Numero
  cantidad: Numero
  cantidad_base: Numero
  precio_unitario: Numero | null
  precio_unitario_moneda: string | null
  subtotal: Numero | null
  subtotal_moneda: string | null
  impuesto: string
  porcentaje_impuesto: Numero
  cantidad_recibida_base: Numero
  notas: string | null
  updated_at: string
}

/** Una fila de compras_orden_desglose o de compras_ordenes_impuestos. */
export type Impuesto = {
  impuesto: string
  impuesto_nombre: string
  porcentaje: Numero
  base: Numero
  valor: Numero
  moneda: string
}

export type Recepcion = {
  id: string
  orden_id: string
  estado: EstadoRecepcion
  numero: string | null
  fecha: string
  bodega_id: string | null
  referencia: string | null
  notas: string | null
  mueve_existencias: boolean | null
  entrada_id: string | null
  publicada_en: string | null
  publicada_por: string | null
  anulada_en: string | null
  anulada_por: string | null
  anulacion_motivo: string | null
  updated_at: string
}

export type RecepcionDeLista = Recepcion & { orden_numero: string | null; tercero_nombre: string }

export type LineaRecepcion = {
  id: string
  recepcion_id: string
  orden_linea_id: string
  orden: number
  producto_id: string
  producto_codigo: string
  producto_nombre: string
  unidad: string
  factor: Numero
  cantidad: Numero
  cantidad_base: Numero
  lote_codigo: string | null
  lote_vencimiento: string | null
  updated_at: string
}

/** compras_pendiente: una fila por línea de la orden. */
export type Pendiente = {
  orden_linea_id: string
  producto_id: string
  producto_codigo: string
  producto_nombre: string
  producto_tipo: 'bien' | 'servicio'
  unidad: string
  factor: Numero
  cantidad: Numero
  cantidad_base: Numero
  recibida_base: Numero
  en_borradores_base: Numero
  pendiente_base: Numero
  pendiente: Numero
  unidad_recibir: string
  cantidad_recibir: Numero
}

export type ProductoDeLinea = {
  id: string
  codigo: string
  nombre: string
  unidad_base: string
  impuesto: string
  // Solo llega con Existencias (la columna la añade 24-inventario.sql)
  seguimiento?: 'ninguno' | 'lote' | 'serie'
}

export type Proveedor = {
  id: string
  nombre: string
  tipo_documento: TipoDocumento
  numero_documento: string
  digito_verificacion: number | null
}
