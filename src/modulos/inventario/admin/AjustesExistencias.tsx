import { useCallback, useEffect, useState } from 'react'
import ErrorCarga from '../../../components/ErrorCarga'
import { SkeletonLineas } from '../../../components/Skeleton'
import { useAvisos } from '../../../context/AvisosContext'
import CabeceraAdmin from '../../../pages/admin/CabeceraAdmin'
import { guardarNegativas, leerNegativas, traducirError } from '../lib/datos'

// Administración → Existencias (solo administrador):
// instalacion.ajustes.inventario.negativas.

export function AjustesExistenciasVista({
  negativas,
  error,
  guardando,
  alCambiar,
  alReintentar,
}: {
  negativas: boolean | null
  error?: string | null
  guardando?: boolean
  alCambiar: (v: boolean) => void
  alReintentar: () => void
}) {
  return (
    <>
      <CabeceraAdmin titulo="Existencias" />
      {error ? (
        <ErrorCarga causa={error} alReintentar={alReintentar} />
      ) : negativas === null ? (
        <SkeletonLineas n={1} />
      ) : (
        <label className="checkbox-label">
          <input type="checkbox" checked={negativas} disabled={guardando} onChange={(e) => alCambiar(e.target.checked)} />
          <span>Permitir existencias negativas</span>
        </label>
      )}
    </>
  )
}

export default function AjustesExistencias() {
  const avisar = useAvisos()
  const [negativas, setNegativas] = useState<boolean | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const cargar = useCallback(() => {
    setError(null)
    leerNegativas().then(setNegativas, (e) => setError(traducirError(e)))
  }, [])
  useEffect(cargar, [cargar])
  return (
    <AjustesExistenciasVista
      negativas={negativas}
      error={error}
      guardando={guardando}
      alReintentar={cargar}
      alCambiar={(v) => {
        setGuardando(true)
        guardarNegativas(v)
          .then(
            () => {
              setNegativas(v)
              avisar('Ajuste guardado')
            },
            (e) => avisar(traducirError(e), 'error'),
          )
          .finally(() => setGuardando(false))
      }}
    />
  )
}
