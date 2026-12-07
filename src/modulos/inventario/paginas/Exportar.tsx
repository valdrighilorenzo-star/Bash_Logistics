import { useState } from 'react'
import Dialogo from '../../../components/Dialogo'
import { escribirCsv } from '../../crm/lib/csv'
import { descargar } from '../../crm/paginas/Exportar'
import { traducirError } from '../lib/datos'
import { DemasiadasFilas, TOPE_EXPORTAR } from '../lib/exportador'

// Exportar saldos o kardex con los filtros de la pantalla (7.7). No es un
// permiso aparte: quien lee lo recorre por la API.
export default function Exportar({
  titulo,
  archivo,
  generar,
  onClose,
}: {
  titulo: string
  archivo: string
  generar: () => Promise<string[][]>
  onClose: () => void
}) {
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function exportar() {
    setOcupado(true)
    setError(null)
    try {
      descargar(archivo, escribirCsv(await generar()))
      onClose()
    } catch (e) {
      setError(
        e instanceof DemasiadasFilas
          ? `Hay más de ${TOPE_EXPORTAR.toLocaleString('es-CO')} filas con estos filtros. Filtra y exporta por partes.`
          : traducirError(e),
      )
    } finally {
      setOcupado(false)
    }
  }

  return (
    <Dialogo titulo={titulo} onClose={onClose}>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <div className="form-actions">
        <button type="button" className="btn-ghost" onClick={onClose}>
          Cancelar
        </button>
        <button type="button" className="btn-primary" disabled={ocupado} onClick={exportar} data-foco>
          {ocupado ? 'Exportando…' : 'Descargar CSV'}
        </button>
      </div>
    </Dialogo>
  )
}
