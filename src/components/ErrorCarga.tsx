import EstadoVacio from './EstadoVacio'

/** Una carga que falló: qué pasó y Reintentar. */
export default function ErrorCarga({ causa, alReintentar }: { causa: string; alReintentar?: () => void }) {
  return (
    <EstadoVacio
      causa={causa}
      accion={
        alReintentar && (
          <button type="button" className="btn-ghost" onClick={alReintentar}>
            Reintentar
          </button>
        )
      }
    />
  )
}
