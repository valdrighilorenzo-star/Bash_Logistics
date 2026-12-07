// Tipos del módulo Existencias (docs/modulos/inventario.md). Forma de las
// filas y funciones de supabase/esquema/24-inventario.sql; las cantidades y
// los importes llegan como número o como texto numérico.

export type Numero = number | string

export type TipoDocumento = 'entrada' | 'salida' | 'traslado' | 'conteo'
export type EstadoDocumento = 'borrador' | 'publicado' | 'anulado'
import type { Seguimiento } from '../../productos/lib/tipos'
export type { Seguimiento }

/** Líneas por documento (inventario_aplicar e inventario_importar_conteo). */
export const TOPE_LINEAS = 500

export type Bodega = {
  id: string
  codigo: string
  nombre: string
  tipo: 'interna' | 'proveedor' | 'cliente' | 'ajuste'
  sistema: boolean
  archivado_en: string | null
}

export type Documento = {
  id: string
  tipo: TipoDocumento
  estado: EstadoDocumento
  numero: string | null
  fecha: string
  bodega_id: string
  bodega_destino_id: string | null
  referencia: string | null
  notas: string | null
  publicado_en: string | null
  publicado_por: string | null
  anulado_en: string | null
  anulado_por: string | null
  anulacion_motivo: string | null
  // manual, o el módulo que lo creó por la interfaz externa (24b); el de
  // otro módulo solo se anula desde ese módulo
  origen: 'manual' | 'compras' | 'ventas'
  origen_id: string | null
  updated_at: string
}

export type DocumentoDeLista = Documento & { lineas: number }

export type Linea = {
  id: string
  documento_id: string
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
  cantidad_sistema: Numero | null
  contada: boolean
  updated_at: string
}

export type CostoLinea = {
  linea_id: string
  costo_unitario: Numero
  costo_unitario_moneda: string
  // Huella: producto y unidad de la línea cuando se escribió el costo
  producto_id: string
  unidad: string
}

export type ProductoBasico = {
  id: string
  codigo: string
  nombre: string
  unidad_base: string
  seguimiento: Seguimiento
}

// Fila de inventario_saldos_buscar
export type Saldo = {
  producto_id: string
  producto_codigo: string
  producto_nombre: string
  unidad_base: string
  bodega_id: string
  bodega_codigo: string
  bodega_nombre: string
  lote_id: string | null
  lote_codigo: string | null
  vencimiento: string | null
  cantidad: Numero
  minimo: Numero | null
  maximo: Numero | null
  nivel: 'bajo' | 'sobre' | null
  costo_promedio: Numero | null
  valor: Numero | null
  moneda: string | null
  total: Numero
}

// Fila de inventario_kardex
export type Movimiento = {
  movimiento_id: number
  fecha: string
  documento_id: string
  documento_tipo: TipoDocumento
  documento_numero: string | null
  desde_codigo: string
  hacia_codigo: string
  lote_codigo: string | null
  entra: Numero | null
  sale: Numero | null
  cantidad_acumulada: Numero
  revierte_id: number | null
  costo_unitario: Numero | null
  valor: Numero | null
  costo_promedio_despues: Numero | null
  moneda: string | null
}

export type Nivel = {
  producto_id: string
  bodega_id: string
  minimo: Numero | null
  maximo: Numero | null
}

export const TIPOS_DOCUMENTO: { valor: TipoDocumento; label: string }[] = [
  { valor: 'entrada', label: 'Entrada' },
  { valor: 'salida', label: 'Salida' },
  { valor: 'traslado', label: 'Traslado' },
  { valor: 'conteo', label: 'Ajuste por conteo' },
]

export const ESTADOS_DOCUMENTO: { valor: EstadoDocumento; label: string }[] = [
  { valor: 'borrador', label: 'Borrador' },
  { valor: 'publicado', label: 'Publicado' },
  { valor: 'anulado', label: 'Anulado' },
]

export const nombreTipoDocumento = (t: string) => TIPOS_DOCUMENTO.find((x) => x.valor === t)?.label ?? t
export const nombreEstado = (e: string) => ESTADOS_DOCUMENTO.find((x) => x.valor === e)?.label ?? e

const VIRTUALES: Record<string, string> = { PROVEEDOR: 'Proveedores', CLIENTE: 'Clientes', AJUSTE: 'Ajustes' }

/** Las ubicaciones virtuales se nombran; una bodega se muestra por su código. */
export const nombreUbicacion = (codigo: string) => VIRTUALES[codigo] ?? codigo
