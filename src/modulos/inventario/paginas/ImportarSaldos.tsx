import { useRef, useState } from 'react'
import { Link } from 'react-router'
import Dialogo from '../../../components/Dialogo'
import { useAvisos } from '../../../context/AvisosContext'
import { escribirCsv, leerCsv } from '../../crm/lib/csv'
import { descargar } from '../../crm/paginas/Exportar'
import type { SeparadorDecimal } from '../../productos/lib/numeros'
import type { Unidad } from '../../productos/lib/tipos'
import { borrarDocumento, crearDocumento, importarConteo, SinFilas, traducirError } from '../lib/datos'
import {
  combinar,
  contar,
  filasReporte,
  mapear,
  partirEnDocumentos,
  plantilla,
  referenciaImportacion,
  type FilaResultado,
  type FilaRpc,
  type Mapeo,
} from '../lib/importador'
import type { Bodega } from '../lib/tipos'

// Importar saldos iniciales (7.6): archivo y bodega, un ajuste por conteo en
// borrador por cada tramo, simulacro en la base, escritura y reporte. La
// importación no publica: publicar es el paso siguiente, con su revisión.

export type DocumentoImportado = { id: string; referencia: string }

export type Fase =
  | { fase: 'archivo'; error: string | null; leyendo: boolean }
  | { fase: 'simulando'; hechas: number; total: number }
  | { fase: 'vista'; mapeo: Mapeo; previa: FilaResultado[]; documentos: number }
  | { fase: 'escribiendo'; mapeo: Mapeo; previa: FilaResultado[]; hechas: number; total: number }
  | { fase: 'fin'; mapeo: Mapeo; previa: FilaResultado[]; final: FilaResultado[]; creados: DocumentoImportado[]; cancelada: boolean }

type VistaProps = {
  estado: Fase
  bodegas: Bodega[]
  bodega: string
  separador: SeparadorDecimal
  alBodega: (id: string) => void
  alSeparador: (s: SeparadorDecimal) => void
  alArchivo: (f: File) => void
  alPlantilla: () => void
  alEscribir: () => void
  alDetener: () => void
  alReporte: () => void
  alCerrar: () => void
}

export function ImportarSaldosVista(p: VistaProps) {
  const { estado } = p
  if (estado.fase === 'archivo') {
    return (
      <>
        <div className="inv-form">
          <label>
            <span>Bodega</span>
            <select value={p.bodega} disabled={estado.leyendo} onChange={(e) => p.alBodega(e.target.value)}>
              {p.bodegas
                .filter((b) => !b.archivado_en)
                .map((b) => (
                  <option key={b.id} value={b.id}>
                    {b.nombre}
                  </option>
                ))}
            </select>
          </label>
          <label>
            <span>Separador decimal</span>
            <select value={p.separador} disabled={estado.leyendo} onChange={(e) => p.alSeparador(e.target.value as SeparadorDecimal)}>
              <option value=",">Coma (1.250,5)</option>
              <option value=".">Punto (1,250.5)</option>
            </select>
          </label>
          <label>
            <span>Archivo CSV</span>
            <input autoComplete="off" type="file" accept=".csv,text/csv" disabled={estado.leyendo || !p.bodega} onChange={(e) => e.target.files?.[0] && p.alArchivo(e.target.files[0])} />
          </label>
        </div>
        {estado.error && (
          <p className="error" role="alert">
            {estado.error}
          </p>
        )}
        <div className="form-actions">
          <button type="button" className="btn-ghost" onClick={p.alPlantilla}>
            Descargar plantilla
          </button>
          <button type="button" className="btn-ghost" onClick={p.alCerrar}>
            Cancelar
          </button>
        </div>
      </>
    )
  }
  if (estado.fase === 'simulando') {
    return (
      <>
        <p role="status">
          Revisando {estado.hechas} de {estado.total}…
        </p>
        <div className="form-actions">
          <button type="button" className="btn-ghost" onClick={p.alCerrar}>
            Cancelar
          </button>
        </div>
      </>
    )
  }

  const { mapeo, previa } = estado
  const c = contar(previa)
  const errores = previa.filter((f) => f.accion === 'error').map((f) => `Fila ${f.fila}: ${f.errores.join('; ')}`)
  return (
    <>
      <ul className="inv-lista">
        <li>Crear: {c.crear}</li>
        <li>Con error: {c.error}</li>
        {mapeo.omitidas > 0 && <li>Filas de ejemplo omitidas: {mapeo.omitidas}</li>}
        {estado.fase === 'vista' && <li>Ajustes por conteo: {estado.documentos}</li>}
      </ul>
      {mapeo.costoIgnorado && <p className="small muted">La columna de costo se ignora: no tienes permiso para ver costos.</p>}
      {errores.length > 0 && (
        <details>
          <summary>Errores por fila ({errores.length})</summary>
          <ul className="inv-lista">
            {errores.slice(0, 200).map((l) => (
              <li key={l}>{l}</li>
            ))}
          </ul>
        </details>
      )}
      {estado.fase === 'escribiendo' && (
        <p role="status">
          Escribiendo {estado.hechas} de {estado.total}…
        </p>
      )}
      {estado.fase === 'fin' && (
        <>
          <p role="status">
            {estado.cancelada ? 'Importación detenida.' : 'Importación terminada.'} Líneas escritas: {contar(estado.final).crear}.
          </p>
          {estado.final.some((f) => f.accion === 'error') && (
            <p className="error" role="alert">
              Hubo filas con error al escribir; revisa el reporte y los documentos antes de reintentar.
            </p>
          )}
          <ul className="inv-lista">
            {estado.creados.map((d) => (
              <li key={d.id}>
                <Link to={`/inventario/documentos/${d.id}`}>{d.referencia}</Link>
              </li>
            ))}
          </ul>
        </>
      )}
      <div className="form-actions">
        {estado.fase === 'vista' && (
          <>
            <button type="button" className="btn-ghost" onClick={p.alCerrar}>
              Cancelar
            </button>
            <button type="button" className="btn-primary" disabled={c.crear === 0} onClick={p.alEscribir}>
              Importar {c.crear} líneas
            </button>
          </>
        )}
        {estado.fase === 'escribiendo' && (
          <button type="button" className="btn-ghost" onClick={p.alDetener}>
            Detener
          </button>
        )}
        {estado.fase === 'fin' && (
          <>
            <button type="button" className="btn-ghost" onClick={p.alReporte}>
              Descargar reporte
            </button>
            <button type="button" className="btn-primary" onClick={p.alCerrar}>
              Cerrar
            </button>
          </>
        )}
      </div>
    </>
  )
}

const conError = (filas: FilaRpc[], mensaje: string): FilaResultado[] => filas.map((f) => ({ fila: f.fila, accion: 'error', errores: [mensaje] }))

type Tramo = DocumentoImportado & { filas: FilaRpc[] }

export default function ImportarSaldos({
  bodegas,
  unidades,
  verCostos,
  hoy,
  onClose,
}: {
  bodegas: Bodega[]
  unidades: Unidad[]
  verCostos: boolean
  hoy: string
  onClose: () => void
}) {
  const avisar = useAvisos()
  const [estado, setEstado] = useState<Fase>({ fase: 'archivo', error: null, leyendo: false })
  const [bodega, setBodega] = useState(() => bodegas.find((b) => !b.archivado_en)?.id ?? '')
  const [separador, setSeparador] = useState<SeparadorDecimal>(',')
  // Borradores creados para la vista previa y todavía sin líneas
  const vacios = useRef<string[]>([])
  const tramos = useRef<Tramo[]>([])
  const cancelar = useRef(false)

  async function borrarVacios() {
    const ids = vacios.current
    vacios.current = []
    for (const id of ids) {
      try {
        await borrarDocumento(id)
      } catch (e) {
        // Sin filas: el alta no llegó a guardarse
        if (!(e instanceof SinFilas)) avisar('Quedó un ajuste por conteo vacío en Documentos', 'error')
      }
    }
  }

  async function revisar(archivo: File) {
    cancelar.current = false
    setEstado({ fase: 'archivo', error: null, leyendo: true })
    try {
      await borrarVacios()
      const mapeo = mapear({ filas: leerCsv(await archivo.text()), unidades, separador, verCostos })
      if (mapeo.error) {
        setEstado({ fase: 'archivo', error: mapeo.error, leyendo: false })
        return
      }
      const grupos = partirEnDocumentos(mapeo.filas)
      const total = grupos.reduce((n, g) => n + g.length, 0)
      const base: FilaResultado[] = []
      tramos.current = []
      let hechas = 0
      setEstado({ fase: 'simulando', hechas, total })
      for (const [i, filas] of grupos.entries()) {
        if (cancelar.current) break
        const referencia = referenciaImportacion(i, grupos.length)
        // El id se anota antes del alta: si se pierde la respuesta, también se limpia
        const id = crypto.randomUUID()
        vacios.current.push(id)
        const d = await crearDocumento(id, {
          tipo: 'conteo',
          fecha: hoy,
          bodega_id: bodega,
          bodega_destino_id: null,
          referencia,
          notas: null,
          creado_via: 'importacion',
        })
        tramos.current.push({ id: d.id, referencia, filas })
        if (cancelar.current) break
        base.push(...(await importarConteo(d.id, filas, true)))
        hechas += filas.length
        setEstado({ fase: 'simulando', hechas, total })
      }
      // Se cerró el diálogo mientras se revisaba
      if (cancelar.current) {
        await borrarVacios()
        return
      }
      setEstado({ fase: 'vista', mapeo, previa: combinar(mapeo.filas, base), documentos: grupos.length })
    } catch (e) {
      await borrarVacios()
      setEstado({ fase: 'archivo', error: traducirError(e), leyendo: false })
    }
  }

  async function escribir() {
    if (estado.fase !== 'vista') return
    const { mapeo, previa } = estado
    const buenas = new Set(previa.filter((f) => f.accion === 'crear').map((f) => f.fila))
    const total = buenas.size
    const final: FilaResultado[] = []
    const creados: DocumentoImportado[] = []
    let hechas = 0
    cancelar.current = false
    setEstado({ fase: 'escribiendo', mapeo, previa, hechas, total })
    for (const t of tramos.current) {
      if (cancelar.current) break
      const filas = t.filas.filter((f) => buenas.has(f.fila))
      if (!filas.length) continue
      try {
        const r = await importarConteo(t.id, filas, false)
        final.push(...r)
        if (r.some((f) => f.accion === 'crear')) {
          vacios.current = vacios.current.filter((id) => id !== t.id)
          creados.push(t)
        }
      } catch (e) {
        // Sin respuesta no se sabe si se escribió: el documento se conserva
        final.push(...conError(filas, traducirError(e)))
        vacios.current = vacios.current.filter((id) => id !== t.id)
        creados.push(t)
      }
      hechas += filas.length
      setEstado({ fase: 'escribiendo', mapeo, previa, hechas, total })
    }
    await borrarVacios()
    setEstado({ fase: 'fin', mapeo, previa, final, creados, cancelada: cancelar.current })
  }

  const ocupado = estado.fase === 'simulando' || estado.fase === 'escribiendo' || (estado.fase === 'archivo' && estado.leyendo)

  function cerrar() {
    cancelar.current = true
    // Escribiendo, el bucle en curso borra al terminar los que queden vacíos
    if (estado.fase === 'vista') void borrarVacios().then(onClose)
    else onClose()
  }

  return (
    <Dialogo
      titulo="Importar saldos iniciales"
      onClose={cerrar}
      cerrarAlFondo={!ocupado}
      sucio={() => estado.fase === 'vista' || ocupado}
      className="modal-ancho"
    >
      <ImportarSaldosVista
        estado={estado}
        bodegas={bodegas}
        bodega={bodega}
        separador={separador}
        alBodega={setBodega}
        alSeparador={setSeparador}
        alArchivo={(f) => void revisar(f)}
        alPlantilla={() => descargar('plantilla-saldos-iniciales.csv', escribirCsv(plantilla(verCostos)))}
        alEscribir={() => void escribir()}
        alDetener={() => {
          cancelar.current = true
        }}
        alReporte={() => {
          if (estado.fase === 'fin') descargar('reporte-saldos-iniciales.csv', escribirCsv(filasReporte(estado.mapeo.filas, estado.previa, estado.final)))
        }}
        alCerrar={cerrar}
      />
    </Dialogo>
  )
}
