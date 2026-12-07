import { useState } from 'react'
import Dialogo from '../../../components/Dialogo'
import { escribirCsv } from '../../crm/lib/csv'
import { descargar } from '../../crm/paginas/Exportar'
import { tercerosParaExportar, traducirError } from '../lib/datos'
import { exportarTerceros } from '../lib/exportador'
import type { FiltrosTerceros } from '../lib/filtros'
import { nombreNaturaleza, nombreRol } from '../lib/tipos'
import { cuantosTerceros } from '../lib/vistas'

const hoy = () => new Date(Date.now() - 5 * 3600 * 1000).toISOString().slice(0, 10)

export function resumenFiltros(f: FiltrosTerceros): string[] {
  const s: string[] = []
  if (f.q.trim()) s.push(`Búsqueda: ${f.q.trim()}`)
  if (f.rol) s.push(`Rol: ${nombreRol(f.rol)}`)
  if (f.naturaleza) s.push(nombreNaturaleza(f.naturaleza))
  if (f.archivados) s.push('Con archivados')
  return s
}

// Exporta la lista filtrada por terceros_exportar, que exige
// exportar_terceros y deja la fila de auditoría
export default function Exportar({ filtros, total, onClose }: { filtros: FiltrosTerceros; total: number; onClose: () => void }) {
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState<string | null>(null)

  async function exportar() {
    setOcupado(true)
    setError(null)
    try {
      descargar(`terceros-${hoy()}.csv`, escribirCsv(exportarTerceros(await tercerosParaExportar(filtros))))
      onClose()
    } catch (e) {
      setError(traducirError(e))
    } finally {
      setOcupado(false)
    }
  }

  return (
    <Dialogo titulo="Exportar terceros" onClose={onClose}>
      <p>{cuantosTerceros(total)} con los filtros actuales.</p>
      <ul className="ter-lista small">
        {resumenFiltros(filtros).map((r) => (
          <li key={r}>{r}</li>
        ))}
      </ul>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <div className="form-actions">
        <button type="button" className="btn-ghost" onClick={onClose}>
          Cancelar
        </button>
        <button type="button" className="btn-primary" disabled={ocupado || total === 0} onClick={exportar} data-foco>
          {ocupado ? 'Exportando…' : 'Descargar CSV'}
        </button>
      </div>
    </Dialogo>
  )
}
