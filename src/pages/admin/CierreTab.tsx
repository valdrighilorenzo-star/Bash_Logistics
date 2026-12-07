import { useCallback, useEffect, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../components/Dialogo'
import ErrorCarga from '../../components/ErrorCarga'
import EstadoVacio from '../../components/EstadoVacio'
import { SkeletonLineas } from '../../components/Skeleton'
import { useAvisos } from '../../context/AvisosContext'
import { useInstalacion } from '../../context/InstalacionContext'
import { errorBloqueo, leerHistorialBloqueo, moverBloqueo, validarCierre, type HistorialBloqueo } from '../../lib/bloqueo'
import { hoyEnZona } from '../../lib/fechas'
import CabeceraAdmin from './CabeceraAdmin'

// Administración → Cierre (solo administrador): la fecha de bloqueo del
// núcleo y su historial. Es del núcleo: se ve sin Existencias activo.

const fmtCuando = (iso: string) =>
  new Date(iso).toLocaleString('es-CO', { year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' })

export function CierreVista({
  historial,
  error,
  alCerrar,
  alReintentar,
}: {
  historial: HistorialBloqueo | null
  error?: string | null
  alCerrar: () => void
  alReintentar: () => void
}) {
  const vigente = historial?.lista[0]
  return (
    <section>
      <CabeceraAdmin titulo="Cierre">
        {historial && !error && (
          <button type="button" className="btn-primary" onClick={alCerrar}>
            Cerrar hasta
          </button>
        )}
      </CabeceraAdmin>
      {error ? (
        <ErrorCarga causa={error} alReintentar={alReintentar} />
      ) : !historial ? (
        <SkeletonLineas n={3} />
      ) : !vigente ? (
        <EstadoVacio causa="Sin fecha de bloqueo." />
      ) : (
        <>
          <p>
            Cerrado hasta el <strong>{vigente.fecha}</strong>
          </p>
          <div className="table-scroll">
            <table className="table">
              <thead>
                <tr>
                  <th scope="col">Fecha</th>
                  <th scope="col">Motivo</th>
                  <th scope="col">Autor</th>
                  <th scope="col">Registrado</th>
                </tr>
              </thead>
              <tbody>
                {historial.lista.map((b) => (
                  <tr key={b.id}>
                    <td style={{ whiteSpace: 'nowrap' }}>{b.fecha}</td>
                    <td>{b.motivo}</td>
                    <td>{(b.autor_id && historial.nombres.get(b.autor_id)) || '—'}</td>
                    <td className="muted" style={{ whiteSpace: 'nowrap' }}>
                      {fmtCuando(b.created_at)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      )}
    </section>
  )
}

export function DialogoCierre({ vigente, hoy, onClose, onGuardado }: { vigente: string | null; hoy: string; onClose: () => void; onGuardado: () => void }) {
  const [fecha, setFecha] = useState('')
  const [motivo, setMotivo] = useState('')
  const [errores, setErrores] = useState<{ fecha?: string; motivo?: string }>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  // Una fecha anterior a la vigente reabre lo que estaba cerrado
  const reabre = !!fecha && !!vigente && fecha < vigente

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const malos = validarCierre(fecha, motivo, hoy)
    setErrores(malos)
    if (Object.keys(malos).length) return
    setError(null)
    setGuardando(true)
    try {
      await moverBloqueo(fecha, motivo.trim())
      onGuardado()
    } catch (err) {
      setError(errorBloqueo(err))
    } finally {
      setGuardando(false)
    }
  }

  const aviso = (m?: string) =>
    m && (
      <span className="error small" role="alert">
        {m}
      </span>
    )

  return (
    <Dialogo titulo="Cerrar hasta" onClose={onClose} onSubmit={enviar} sucio={() => !!fecha || !!motivo} guardando={guardando}>
      <label className="form-field">
        <span>Fecha *</span>
        <input type="date" autoComplete="off" required max={hoy} value={fecha} onChange={(e) => setFecha(e.target.value)} />
        {aviso(errores.fecha)}
      </label>
      <label className="form-field">
        <span>Motivo *</span>
        <textarea autoComplete="off" required maxLength={300} rows={3} value={motivo} onChange={(e) => setMotivo(e.target.value)} />
        {aviso(errores.motivo)}
      </label>
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando}>
          {guardando ? 'Guardando…' : reabre ? 'Reabrir' : 'Cerrar periodo'}
        </button>
      </div>
    </Dialogo>
  )
}

export default function CierreTab() {
  const avisar = useAvisos()
  const hoy = hoyEnZona(useInstalacion().instalacion?.zona_horaria)
  const [historial, setHistorial] = useState<HistorialBloqueo | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [abierto, setAbierto] = useState(false)
  const cargar = useCallback(() => {
    setError(null)
    leerHistorialBloqueo().then(setHistorial, (e) => setError(errorBloqueo(e)))
  }, [])
  useEffect(cargar, [cargar])
  return (
    <>
      <CierreVista historial={historial} error={error} alCerrar={() => setAbierto(true)} alReintentar={cargar} />
      {abierto && (
        <DialogoCierre
          vigente={historial?.lista[0]?.fecha ?? null}
          hoy={hoy}
          onClose={() => setAbierto(false)}
          onGuardado={() => {
            setAbierto(false)
            avisar('Fecha de bloqueo guardada')
            cargar()
          }}
        />
      )}
    </>
  )
}
