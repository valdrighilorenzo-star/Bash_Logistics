// Costo con que una recepción entra a Existencias (docs/modulos/compras.md,
// 5.4). Lo calcula la base; aquí, la misma regla.

import { aMicro, deMicro } from '../../inventario/lib/cantidades'
import { dividir } from './totales'
import type { Numero } from './tipos'

/** round(precio / factor, 4): costo por unidad base. */
export function costoUnitarioBase(precio: Numero, factor: Numero): string | null {
  const f = aMicro(factor)
  if (f <= 0n) return null
  // En diezmilésimas y de vuelta a millonésimas
  return deMicro(dividir(aMicro(precio) * 10_000n, f) * 100n)
}
