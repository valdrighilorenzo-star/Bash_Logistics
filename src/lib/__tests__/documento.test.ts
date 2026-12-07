import { describe, expect, it } from 'vitest'
import {
  TIPOS_DOCUMENTO,
  calcularDv,
  esTipoDocumento,
  formatearDocumento,
  leerDocumento,
  normalizarNumero,
  numeroValido,
  posibleDvPegado,
  separarNitFusionado,
} from '../documento'

// Las mismas tablas de casos que la sección 23 de rls-simulacion.sql y que
// terceros_normalizar_numero, terceros_dv y terceros_importar
// (docs/modulos/terceros.md, 2.2 y 6.3): navegador y base no se separan.
// Sin NIT de empresas reales salvo el de la DIAN (800197268), el ejemplo que
// ella publica.

describe('documento: tipos', () => {
  it('trae los nueve tipos con clave corta', () => {
    expect(TIPOS_DOCUMENTO.map((t) => t.clave)).toEqual(['cc', 'ce', 'ti', 'nit', 'pas', 'pep', 'ppt', 'nit_ext', 'doc_ext'])
    expect(esTipoDocumento('nit')).toBe(true)
    expect(esTipoDocumento('NIT')).toBe(false)
    expect(esTipoDocumento('rut')).toBe(false)
  })
})

describe('documento: normalización (23.3, 23.6, 23.8)', () => {
  it.each([
    ['nit', '900.123.456-8', '900123456', 8],
    ['nit', '900123456 - 8', '900123456', 8],
    ['nit', '900-123-456-8', '900123456', 8],
    ['nit', '900123456-7', '900123456', 7],
    ['nit', '9001234568', '9001234568', null],
    ['nit', '900123456-', '900123456', null],
    ['nit', '800197268', '800197268', null],
    ['ce', ' ab 12.345 ', 'AB12345', null],
    ['cc', '1.020.304', '1020304', null],
    ['cc', '0123', '0123', null],
    ['cc', '900123456-8', '9001234568', null],
    ['pas', 'ab-12,345', 'AB12345', null],
    ['nit', '', '', null],
  ] as const)('%s «%s» → %s con DV %s', (tipo, texto, numero, dv) => {
    expect(leerDocumento(tipo, texto)).toEqual({ numero, dv })
    expect(normalizarNumero(tipo, texto)).toBe(numero)
  })

  it.each([
    ['nit', '900123456', true],
    ['cc', '1020304', true],
    ['cc', '0123', false],
    ['ti', '12', false],
    ['nit', '90012345A', false],
    ['nit', '1234567890123456', false],
    ['ce', 'AB12345', true],
    ['pas', 'AB', false],
    ['doc_ext', 'A'.repeat(21), false],
    ['ce', 'ab12345', false],
  ] as const)('%s %s válido: %s', (tipo, numero, valido) => {
    expect(numeroValido(tipo, numero)).toBe(valido)
  })
})

describe('documento: dígito de verificación (23.4, 23.5)', () => {
  it.each([
    ['800197268', 4],
    ['900123456', 8],
    ['900000002', 1],
    ['900000009', 0],
    ['10203040', 3],
  ])('%s → %s', (numero, dv) => {
    expect(calcularDv(numero)).toBe(dv)
  })

  it('una entrada que no son de 1 a 15 cifras da null', () => {
    expect(calcularDv('12A')).toBeNull()
    expect(calcularDv('1'.repeat(16))).toBeNull()
    expect(calcularDv('')).toBeNull()
    expect(calcularDv('900 123')).toBeNull()
    expect(calcularDv('1'.repeat(15))).not.toBeNull()
  })
})

describe('documento: DV pegado (2.2, 23.21)', () => {
  it.each([
    ['9001234568', true],
    ['8001972684', true],
    ['1020304050', false],
    ['900123456', false],
    ['90012345678', false],
    ['9001234567', false],
    // Con guion el DV ya va aparte
    ['900123456-8', false],
    ['900.123.456.8', true],
  ])('NIT %s: %s', (texto, si) => {
    expect(posibleDvPegado('nit', texto)).toBe(si)
  })

  it('solo en un NIT', () => {
    expect(posibleDvPegado('cc', '9001234568')).toBe(false)
    expect(posibleDvPegado('nit_ext', '9001234568')).toBe(false)
  })

  it('falso negativo previsto: el NIT de una persona natural (su cédula) con el DV pegado', () => {
    // Cédula 10203040, DV 3: nueve cifras que empiezan por 1
    expect(calcularDv('10203040')).toBe(3)
    expect(posibleDvPegado('nit', '102030403')).toBe(false)
  })

  it('falso positivo previsto: diez cifras que empiezan por 9 y cuya última coincide por azar', () => {
    // 912345678 tiene DV 2: un NIT de diez cifras 9123456782 se toma por pegado
    expect(calcularDv('912345678')).toBe(2)
    expect(posibleDvPegado('nit', '9123456782')).toBe(true)
  })

  it('separarNitFusionado parte solo lo que cumple la regla', () => {
    expect(separarNitFusionado('9001234568')).toEqual({ numero: '900123456', dv: 8 })
    expect(separarNitFusionado('8001972684')).toEqual({ numero: '800197268', dv: 4 })
    expect(separarNitFusionado('9001234567')).toBeNull()
    expect(separarNitFusionado('1020304050')).toBeNull()
  })
})

describe('documento: formato', () => {
  it.each([
    ['nit', '900123456', 8, 'NIT 900.123.456-8'],
    ['nit', '900123456', null, 'NIT 900.123.456'],
    ['cc', '1020304', null, 'CC 1.020.304'],
    ['ti', '123', null, 'TI 123'],
    ['pas', 'AB12345', null, 'Pasaporte AB12345'],
    ['ce', 'AB12345', null, 'CE AB12345'],
    ['nit_ext', '12345678901', null, 'NIT de otro país 12345678901'],
  ] as const)('%s %s %s → %s', (tipo, numero, dv, texto) => {
    expect(formatearDocumento(tipo, numero, dv)).toBe(texto)
  })

  it('el DV solo se pinta en un NIT', () => {
    expect(formatearDocumento('cc', '1020304', 3)).toBe('CC 1.020.304')
  })
})
