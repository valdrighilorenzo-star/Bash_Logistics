import { describe, expect, it } from 'vitest'
import { errorBloqueo, validarCierre } from '../../../lib/bloqueo'
import { botonesConNombre, maxUnaPrimaria, renderEstatico, sinEmojis } from '../../../test/render'
import { CierreVista } from '../CierreTab'

const nada = () => {}

describe('Administración: Cierre', () => {
  it('sin filas, con historial, cargando y error', () => {
    const vacio = renderEstatico(<CierreVista historial={{ lista: [], nombres: new Map() }} alCerrar={nada} alReintentar={nada} />)
    expect(vacio).toContain('Sin fecha de bloqueo.')
    expect(vacio).toContain('Cerrar hasta')
    const html = renderEstatico(
      <CierreVista
        historial={{
          lista: [
            { id: 2, fecha: '2026-10-31', motivo: 'Corrección', autor_id: 'u1', created_at: '2026-12-02T15:00:00Z' },
            { id: 1, fecha: '2026-11-30', motivo: 'Cierre del mes', autor_id: null, created_at: '2026-12-01T15:00:00Z' },
          ],
          nombres: new Map([['u1', 'Persona de prueba']]),
        }}
        alCerrar={nada}
        alReintentar={nada}
      />,
    )
    maxUnaPrimaria(html)
    sinEmojis(html)
    botonesConNombre(html)
    // La vigente es la última registrada, aunque su fecha sea anterior
    expect(html).toContain('<strong>2026-10-31</strong>')
    expect(html).toContain('Persona de prueba')
    expect(renderEstatico(<CierreVista historial={null} alCerrar={nada} alReintentar={nada} />)).toContain('skel')
    const error = renderEstatico(<CierreVista historial={null} error="Sin conexión." alCerrar={nada} alReintentar={nada} />)
    expect(error).toContain('Reintentar')
    expect(error).not.toContain('Cerrar hasta')
  })

  it('fecha no futura y motivo obligatorio', () => {
    expect(validarCierre('2026-12-07', 'Cierre del mes', '2026-12-07')).toEqual({})
    expect(Object.keys(validarCierre('', '  ', '2026-12-07'))).toEqual(['fecha', 'motivo'])
    expect(validarCierre('2026-12-08', 'ab', '2026-12-07').fecha).toBe('La fecha de bloqueo no puede ser futura.')
    expect(errorBloqueo({ code: '23514', hint: 'bloqueo_futuro' })).toBe('La fecha de bloqueo no puede ser futura.')
    expect(errorBloqueo({ code: '42501' })).toBe('Solo un administrador mueve la fecha de bloqueo.')
  })
})
