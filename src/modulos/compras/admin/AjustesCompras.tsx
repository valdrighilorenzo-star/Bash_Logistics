import { useCallback, useEffect, useRef, useState } from 'react'
import ErrorCarga from '../../../components/ErrorCarga'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAvisos } from '../../../context/AvisosContext'
import { useInstalacion } from '../../../context/InstalacionContext'
import CabeceraAdmin from '../../../pages/admin/CabeceraAdmin'
import { aTextoComa } from '../../productos/lib/numeros'
import { esConflicto, guardarUmbral, leerAjusteUmbral, traducirError, type AjusteUmbral } from '../lib/datos'
import { umbralDeCampo } from '../lib/totales'

// Administración → Compras (solo administrador):
// instalacion.ajustes.compras.umbral_aprobacion. Vacío es sin umbral.

export function AjustesComprasVista({
  texto,
  moneda,
  cambiado,
  error,
  errorCampo,
  guardando,
  alEscribir,
  alGuardar,
  alReintentar,
}: {
  /** null mientras no se ha leído. */
  texto: string | null
  moneda: string
  cambiado: boolean
  error?: string | null
  errorCampo?: string | null
  guardando?: boolean
  alEscribir: (v: string) => void
  alGuardar: () => void
  alReintentar: () => void
}) {
  return (
    <>
      <CabeceraAdmin titulo="Compras" />
      {error ? (
        <ErrorCarga causa={error} alReintentar={alReintentar} />
      ) : texto === null ? (
        <SkeletonLineas n={2} />
      ) : (
        <form
          className="admin-form"
          onSubmit={(e) => {
            e.preventDefault()
            alGuardar()
          }}
        >
          <label className="form-field">
            <span className="form-label">Umbral de aprobación{moneda ? ` (${moneda})` : ''}</span>
            <input autoComplete="off" inputMode="decimal" maxLength={24} disabled={guardando} value={texto} onChange={(e) => alEscribir(e.target.value)} />
          </label>
          {errorCampo && (
            <p className="error small" role="alert">
              {errorCampo}
            </p>
          )}
          <div className="form-actions">
            <button type="submit" className="btn-primary" disabled={guardando || !cambiado}>
              {guardando ? 'Guardando…' : 'Guardar'}
            </button>
          </div>
        </form>
      )}
    </>
  )
}

export default function AjustesCompras() {
  const avisar = useAvisos()
  const moneda = useInstalacion().instalacion?.moneda_base ?? ''
  const [leido, setLeido] = useState<AjusteUmbral | null>(null)
  const [texto, setTexto] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [errorCampo, setErrorCampo] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  // De dos lecturas a la vez solo vale la última
  const seq = useRef(0)
  const cargar = useCallback(() => {
    const n = ++seq.current
    setError(null)
    setErrorCampo(null)
    setLeido(null)
    leerAjusteUmbral().then(
      (a) => {
        if (n !== seq.current) return
        setLeido(a)
        setTexto(aTextoComa(a.umbral))
      },
      (e) => {
        if (n === seq.current) setError(traducirError(e))
      },
    )
  }, [])
  useEffect(cargar, [cargar])

  function guardar() {
    if (!leido) return
    const r = umbralDeCampo(texto)
    if ('error' in r) {
      setErrorCampo(r.error)
      return
    }
    setErrorCampo(null)
    setGuardando(true)
    guardarUmbral(leido, r.umbral)
      .then(
        () => {
          avisar('Ajuste guardado')
          // La marca cambió: se vuelve a leer antes de otro guardado
          cargar()
        },
        (e) => {
          if (!esConflicto(e)) {
            avisar(traducirError(e), 'error')
            return
          }
          avisar('Otra persona cambió los ajustes. Revisa el umbral y vuelve a guardar.', 'error')
          cargar()
        },
      )
      .finally(() => setGuardando(false))
  }

  return (
    <AjustesComprasVista
      texto={leido ? texto : null}
      moneda={moneda}
      cambiado={!!leido && texto !== aTextoComa(leido.umbral)}
      error={error}
      errorCampo={errorCampo}
      guardando={guardando}
      alEscribir={setTexto}
      alGuardar={guardar}
      alReintentar={cargar}
    />
  )
}
