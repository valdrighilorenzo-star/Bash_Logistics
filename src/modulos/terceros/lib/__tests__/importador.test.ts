import { describe, expect, it } from 'vitest'
import { combinar, filasReporte, leerRespuesta, leerTipo, lineasAvisos, mapear, TOPE_FILAS } from '../importador'

const filas = (...f: string[][]) => mapear([['Naturaleza', 'Tipo de documento', 'Número', 'Razón social', 'Nombres', 'Cliente', 'Plazo cliente', 'Responsable de IVA'], ...f])

describe('importador de terceros', () => {
  it('el tipo admite clave, nombre, sigla y código DIAN', () => {
    for (const v of ['cc', 'CC', 'Cédula de ciudadanía', '13']) expect(leerTipo(v), v).toBe('cc')
    expect(leerTipo('31')).toBe('nit')
    expect(leerTipo('Pasaporte')).toBe('pas')
    expect(leerTipo('carné')).toBeNull()
  })

  it('deduce la naturaleza; con razón social y nombres, o con ninguno, es error', () => {
    const m = filas(['', 'NIT', '900.123.456-8', 'Empresa de prueba'], ['', 'CC', '1020304', '', 'Persona'], ['', 'CC', '1020305', 'X', 'Y'], ['', 'CC', '1020306'])
    expect(m.filas.map((f) => f.datos.naturaleza)).toEqual(['juridica', 'natural', undefined, undefined])
    expect(m.filas.map((f) => f.errores.length)).toEqual([0, 0, 1, 1])
    // El número viaja como venía; la base lo normaliza
    expect(m.filas[0].datos.numero_documento).toBe('900.123.456-8')
    expect(m.filas[0].documento).toBe('NIT 900.123.456-8')
  })

  it('una celda vacía no viaja; «sin dato» tampoco', () => {
    const [f] = filas(['jurídica', 'NIT', '900123456', '', '', '', '', 'Sin dato']).filas
    expect(f.datos).toEqual({ fila: 2, naturaleza: 'juridica', tipo_documento: 'nit', numero_documento: '900123456' })
  })

  it('el rol lleva su plazo; un plazo sin rol o fuera de rango es error', () => {
    const m = filas(['', 'CC', '1', 'a', '', 'sí', '30'], ['', 'CC', '2', 'a', '', '', '30'], ['', 'CC', '3', 'a', '', 'sí', '400'])
    expect(m.filas[0].datos.roles).toEqual({ cliente: { condicion_pago_dias: 30 } })
    expect(m.filas[1].errores[0]).toContain('sin marcar Cliente')
    expect(m.filas[2].errores[0]).toContain('0 a 365')
  })

  it('marca los repetidos por tipo y número normalizado sobre el archivo entero', () => {
    const m = filas(['', 'NIT', '900.123.456', 'a'], ['', 'NIT', '900123456-8', 'b'], ['', 'CC', '900123456', 'c'])
    expect(m.filas[0].errores).toEqual(['Documento repetido en las filas 2, 3'])
    expect(m.filas[1].errores).toEqual(['Documento repetido en las filas 2, 3'])
    expect(m.filas[2].errores).toEqual([])
  })

  it('omite el ejemplo y rechaza encabezados desconocidos, sin columnas o demasiadas filas', () => {
    expect(filas(['', 'NIT', 'EJEMPLO-1', 'EJEMPLO-Razón social']).omitidas).toBe(1)
    expect(mapear([['Número', 'Tipo de documento', 'Color']]).error).toContain('Columna desconocida: Color')
    expect(mapear([['Nombres']]).error).toContain('Faltan las columnas')
    expect(mapear(Array.from({ length: TOPE_FILAS + 2 }, () => ['x'])).error).toContain('supera')
  })

  it('traduce la respuesta y arma avisos y reporte', () => {
    const m = filas(['', 'NIT', '9001234568', 'a'], ['', 'NIT', '900123456', 'b'])
    const base = leerRespuesta({
      filas: [
        { fila: 2, accion: 'crear', errores: [], avisos: [{ pista: 'terceros_dv_pegado' }] },
        { fila: 3, accion: 'error', errores: [{ pista: 'terceros_email_check', mensaje: 'x' }], avisos: [] },
      ],
    })
    const previa = combinar(m.filas, base)
    expect(previa[1].errores).toEqual(['El correo no es válido.'])
    expect(lineasAvisos(m.filas, previa)[0]).toContain('NIT 9001234568 → NIT 9.001.234.568')
    expect(filasReporte(m.filas, previa, [])[1][4]).toBe('no escrita')
    expect(() => leerRespuesta(null)).toThrow()
  })
})
