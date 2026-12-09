// Duplicar una orden (docs/modulos/compras.md, 8.2): un borrador nuevo con sus
// líneas. Si la unidad de una línea ya no vale lo mismo, pasa a la unidad base
// y sin precio.

import { aMicro, deMicro } from '../../inventario/lib/cantidades'
import type { ClaseImpuesto, Conversion } from '../../productos/lib/tipos'
import type { LineaOrden, ProductoDeLinea } from './tipos'

export type LineaCopiada = {
  orden: number
  producto_id: string
  unidad: string
  cantidad: string
  precio_unitario: string | null
  // null: la base toma la del producto
  impuesto: string | null
  notas: string | null
}

export function copiarLinea(l: LineaOrden, producto: ProductoDeLinea | undefined, conversiones: Conversion[], clases: ClaseImpuesto[]): LineaCopiada {
  const factorActual =
    producto && l.unidad === producto.unidad_base
      ? '1'
      : conversiones.find((c) => c.producto_id === l.producto_id && c.unidad === l.unidad)?.factor
  const igual = factorActual !== undefined && aMicro(factorActual) === aMicro(l.factor)
  const clase = clases.find((c) => c.clave === l.impuesto)
  return {
    orden: l.orden,
    producto_id: l.producto_id,
    unidad: igual || !producto ? l.unidad : producto.unidad_base,
    cantidad: deMicro(aMicro(igual || !producto ? l.cantidad : l.cantidad_base)),
    precio_unitario: igual && l.precio_unitario !== null ? deMicro(aMicro(l.precio_unitario)) : null,
    // Una clase archivada no se admite en una línea nueva
    impuesto: clase && !clase.archivado_en ? l.impuesto : null,
    notas: l.notas,
  }
}
