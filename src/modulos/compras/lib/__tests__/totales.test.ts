import { describe, expect, it } from 'vitest'
import { desglose, leerUmbral, quedaPorAprobar, subtotalLinea, totales, umbralDeCampo } from '../totales'

// Ejemplo de la sección 5.2 de docs/modulos/compras.md
const lineas = [
  { impuesto: 'iva19', porcentaje: 19, subtotal: subtotalLinea('10', '12345.67') },
  { impuesto: 'iva19', porcentaje: 19, subtotal: subtotalLinea(3, 99999.99) },
  { impuesto: 'excluido', porcentaje: 0, subtotal: subtotalLinea('2.5', '4000') },
]

describe('totales de una orden', () => {
  it('subtotal por línea con dos decimales, la mitad lejos de cero', () => {
    expect(lineas.map((l) => l.subtotal)).toEqual(['123456.7', '299999.97', '10000'])
    expect(subtotalLinea('1', '0.005')).toBe('0.01')
    expect(subtotalLinea('1', '0.0049')).toBe('0')
    expect(subtotalLinea('1', null)).toBeNull()
  })

  it('el impuesto se calcula por clase y las exentas salen con valor cero', () => {
    const d = desglose(lineas)
    expect(d).toEqual([
      { impuesto: 'iva19', porcentaje: '19', base: '423456.67', valor: '80456.77' },
      { impuesto: 'excluido', porcentaje: '0', base: '10000', valor: '0' },
    ])
    expect(totales(d)).toEqual({ subtotal: '433456.67', impuestos: '80456.77', total: '513913.44' })
  })

  it('por línea saldría un centavo menos', () => {
    const porLinea = lineas.slice(0, 2).flatMap((l) => desglose([l]))
    expect(totales(porLinea).impuestos).toBe('80456.76')
  })

  it('una clase con dos porcentajes va en dos filas y una línea sin precio no entra', () => {
    const d = desglose([
      { impuesto: 'iva', porcentaje: '19.0000', subtotal: '100' },
      { impuesto: 'iva', porcentaje: 16, subtotal: '100' },
      { impuesto: 'iva', porcentaje: 19, subtotal: null },
    ])
    expect(d.map((c) => [c.porcentaje, c.base, c.valor])).toEqual([
      ['19', '100', '19'],
      ['16', '100', '16'],
    ])
  })

  it('umbral: ausente es sin umbral, un valor ilegible falla cerrado y el igual no pasa', () => {
    expect(leerUmbral(undefined)).toBeNull()
    expect(leerUmbral(null)).toBeNull()
    expect(leerUmbral(500)).toBe(500)
    expect(leerUmbral('500')).toBe(0)
    expect(leerUmbral(-1)).toBe(0)
    expect(quedaPorAprobar('500', 500)).toBe(false)
    expect(quedaPorAprobar('500.01', 500)).toBe(true)
    expect(quedaPorAprobar('500', null)).toBe(false)
  })

  it('umbral escrito en Administración: vacío es sin umbral; solo importes de cero o más', () => {
    expect(umbralDeCampo('  ')).toEqual({ umbral: null })
    expect(umbralDeCampo('0')).toEqual({ umbral: 0 })
    expect(umbralDeCampo('1.500.000,50')).toEqual({ umbral: 1500000.5 })
    // Lo que la base leería como ilegible (umbral 0) no se guarda
    for (const t of ['-1', 'abc', '1,23456', '100000000000000', '99999999999999,9999']) expect(umbralDeCampo(t), t).toHaveProperty('error')
  })
})
