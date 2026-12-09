import { describe, expect, it } from 'vitest'
import { costoUnitarioBase } from '../costo'

describe('costo por unidad base (5.4)', () => {
  it('el precio de la línea entre su factor, con cuatro decimales', () => {
    expect(costoUnitarioBase('99999.99', 12)).toBe('8333.3325')
    expect(costoUnitarioBase(100, '12')).toBe('8.3333')
  })

  it('sin factor válido no hay costo', () => {
    expect(costoUnitarioBase(100, 0)).toBeNull()
  })
})
