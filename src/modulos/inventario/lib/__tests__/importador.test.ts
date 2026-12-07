import { describe, expect, it } from 'vitest'
import { combinar, filasReporte, leerFecha, leerRespuesta, mapear, partirEnDocumentos, plantilla, referenciaImportacion } from '../importador'

const unidades = [
  { clave: 'und', nombre: 'Unidad' },
  { clave: 'caja', nombre: 'Caja' },
]
const leer = (filas: string[][], verCostos = true) => mapear({ filas, unidades, separador: ',', verCostos })

describe('sin permiso para ver costos', () => {
  it.each(['Costo unitario', 'Costo promedio'])('«%s» se ignora: ninguna fila lleva costo', (encabezado) => {
    const m = leer([['Código', 'Cantidad', encabezado], ['A1', '2', '1.250,5'], ['A2', '1', 'abc']], false)
    expect(m.costoIgnorado).toBe(true)
    expect(m.filas.map((f) => f.datos.costo_unitario)).toEqual([null, null])
    expect(m.filas.flatMap((f) => f.errores)).toEqual([])
  })
})

describe('importador de saldos iniciales', () => {
  it('la plantilla se omite a sí misma y solo trae el costo con ver_costos', () => {
    expect(plantilla(true)[0]).toEqual(['Código', 'Cantidad', 'Unidad', 'Lote', 'Vence', 'Costo unitario'])
    expect(plantilla(false)[0]).not.toContain('Costo unitario')
    expect(leer(plantilla(true))).toMatchObject({ error: null, filas: [], omitidas: 1 })
  })

  it('lee código, cantidad, unidad por nombre, lote, fecha local y costo', () => {
    const r = leer([['Código', 'Cantidad', 'Unidad', 'Lote', 'Vence', 'Costo unitario'], [' a-100 ', '1.250,5', 'Caja', 'l-1', '5/3/2027', '10,25']])
    expect(r.filas[0].errores).toEqual([])
    expect(r.filas[0].datos).toEqual({
      fila: 2, codigo: 'A-100', cantidad: '1250.5', unidad: 'caja', lote: 'L-1', vencimiento: '2027-03-05', costo_unitario: '10.25',
    })
    expect(leerFecha('2027-02-30')).toBeNull()
  })

  it('acepta el archivo de saldos exportado como plantilla', () => {
    const r = leer([
      ['Código', 'Producto', 'Bodega', 'Lote', 'Vence', 'Cantidad', 'Unidad', 'Costo promedio', 'Valor', 'Moneda'],
      ['A-100', 'Producto de prueba', 'PRINCIPAL', '', '', '0', 'und', '', '', ''],
    ])
    expect(r.error).toBeNull()
    expect(r.filas[0].datos).toMatchObject({ cantidad: '0', unidad: 'und', lote: null, costo_unitario: null })
  })

  it('columnas desconocidas o que faltan invalidan el archivo', () => {
    expect(leer([['Código', 'Color']]).error).toContain('Columna desconocida: Color')
    expect(leer([['Código']]).error).toContain('Falta la columna Cantidad')
    expect(leer([]).error).toBe('El archivo está vacío')
  })

  it('marca los repetidos de producto y lote sobre el archivo entero', () => {
    const r = leer([['Código', 'Cantidad', 'Lote'], ['A-100', '1', 'L1'], ['a-100', '2', 'l1'], ['A-100', '3', 'L2'], ['B', '-1', '']])
    expect(r.filas.map((f) => f.errores.length > 0)).toEqual([true, true, false, true])
    expect(r.filas[0].errores[0]).toContain('filas 2, 3')
  })

  it('parte en documentos del tope, sin las filas con error', () => {
    const filas = leer([['Código', 'Cantidad'], ['A', '1'], ['B', 'x'], ['C', '2'], ['D', '3']]).filas
    expect(partirEnDocumentos(filas, 2).map((g) => g.map((f) => f.codigo))).toEqual([['A', 'C'], ['D']])
    expect(referenciaImportacion(0, 2)).toBe('Saldos iniciales 1 de 2')
  })

  it('combina lo del navegador con lo de la base y arma el reporte', () => {
    const filas = leer([['Código', 'Cantidad'], ['A', '1'], ['B', 'x'], ['C', '1']]).filas
    const base = leerRespuesta({ filas: [{ fila: 2, accion: 'crear', errores: [] }, { fila: 4, accion: 'error', errores: [{ pista: 'inventario_lote_requerido' }] }] })
    const previa = combinar(filas, base)
    expect(previa.map((f) => f.accion)).toEqual(['crear', 'error', 'error'])
    expect(previa[2].errores).toEqual(['Falta el lote o la serie.'])
    const reporte = filasReporte(filas, previa, [])
    expect(reporte[1]).toEqual(['2', 'A', '', 'no escrita'])
    expect(() => leerRespuesta({})).toThrow()
  })
})
