import { describe, expect, it } from 'vitest'

// Especificación ejecutable del costo promedio (docs/modulos/inventario.md,
// 6.1 a 6.3). La pantalla no calcula costos: los calcula inventario_aplicar.
// Esto fija en código lo que la base tiene que dar. Cantidades en
// millonésimas e importes en diezmilésimas, enteros, con el round de Postgres
// (mitad lejos de cero).

type Estado = { Q: bigint; V: bigint; C: bigint | null }
type Resultado = Estado & { valor: bigint }

const U = 1_000_000n
const q = (n: number) => BigInt(Math.round(n * 1e6))
const $ = (n: number) => BigInt(Math.round(n * 1e4))

function dividir(a: bigint, b: bigint): bigint {
  const signo = a < 0n !== b < 0n ? -1n : 1n
  const x = a < 0n ? -a : a
  const y = b < 0n ? -b : b
  return signo * ((x * 2n + y) / (y * 2n))
}
// round(V / Q, 4) y round(Q × C, 4) con las escalas de arriba
const porUnidad = (v: bigint, cantidad: bigint) => dividir(v * U, cantidad)
const porCantidad = (cantidad: bigint, c: bigint) => dividir(cantidad * c, U)

/** Entrada valorada en `e`; null: reverso de una salida sin costo conocido. */
function entrar(s: Estado, cantidad: bigint, e: bigint | null): Resultado {
  const Q = s.Q + cantidad
  if (e === null) return { Q, V: s.V, C: s.C, valor: 0n }
  if (s.Q >= 0n) {
    const V = s.V + e
    return { Q, V, C: porUnidad(V, Q), valor: e }
  }
  const C = porUnidad(e, cantidad)
  const V = porCantidad(Q, C)
  return { Q, V, C, valor: V - s.V }
}

function salir(s: Estado, cantidad: bigint): Resultado {
  let sale: bigint
  if (cantidad === s.Q) sale = s.V
  else if (s.Q > 0n) sale = dividir(s.V * cantidad, s.Q)
  else sale = s.C === null ? 0n : porCantidad(cantidad, s.C)
  return { Q: s.Q - cantidad, V: s.V - sale, C: s.C, valor: -sale }
}

const CERO: Estado = { Q: 0n, V: 0n, C: null }

describe('costo promedio (especificación)', () => {
  const p1 = entrar(CERO, q(10), $(1000))
  const p2 = entrar(p1, q(10), $(1300))
  const p3 = salir(p2, q(5))
  const p5 = salir(p3, q(15))

  it('el ejemplo de 6.1', () => {
    expect(p1).toEqual({ Q: q(10), V: $(1000), C: $(100), valor: $(1000) })
    expect(p2).toEqual({ Q: q(20), V: $(2300), C: $(115), valor: $(1300) })
    expect(p3).toEqual({ Q: q(15), V: $(1725), C: $(115), valor: -$(575) })
    // El traslado no cambia nada; la salida de todo deja el valor en cero exacto y conserva C
    expect(p5).toEqual({ Q: 0n, V: 0n, C: $(115), valor: -$(1725) })
  })

  it('6.2: anular la entrada del paso 2 saca al promedio vigente', () => {
    expect(salir(p3, q(10))).toEqual({ Q: q(5), V: $(575), C: $(115), valor: -$(1150) })
  })

  it('6.3: la proporción no acumula el redondeo', () => {
    const uno = salir({ Q: q(3), V: $(100), C: $(33.3333) }, q(1))
    expect(uno.valor).toBe(-$(33.3333))
    expect(uno.V).toBe($(66.6667))
    expect(porUnidad(uno.V, uno.Q)).toBe($(33.3334))
    expect(salir(uno, q(2))).toMatchObject({ V: 0n, valor: -$(66.6667) })
  })

  it('entrada con cantidad negativa: revaluación, con cualquier signo', () => {
    const negativo = salir(p5, q(10))
    expect(negativo).toMatchObject({ Q: -q(10), V: -$(1150), valor: -$(1150) })
    // Más barata que el promedio con que salió lo faltante
    const barata = entrar(negativo, q(20), $(1000))
    expect(barata).toEqual({ Q: q(10), V: $(500), C: $(50), valor: $(1650) })
    const aun = entrar(negativo, q(4), $(800))
    expect(aun).toEqual({ Q: -q(6), V: -$(1200), C: $(200), valor: -$(50) })
  })

  it('reverso de una salida sin costo: entra con valor 0 y C sigue nulo', () => {
    const sin = salir(CERO, q(3))
    expect(sin).toEqual({ Q: -q(3), V: 0n, C: null, valor: 0n })
    expect(entrar(sin, q(3), null)).toEqual({ Q: 0n, V: 0n, C: null, valor: 0n })
  })
})
