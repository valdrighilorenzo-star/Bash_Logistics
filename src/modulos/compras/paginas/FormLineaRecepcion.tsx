import { useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { useIdAlta } from '../../../lib/idAlta'
import { paraCampo } from '../../inventario/lib/cantidades'
import { leerLote, leerSeries } from '../../inventario/lib/lotes'
import { leerDecimal } from '../../productos/lib/numeros'
import type { Unidad } from '../../productos/lib/tipos'
import { borrarLineaRecepcion, crearLineaRecepcion, crearLineasRecepcion, editarLineaRecepcion, esConflicto, traducirError } from '../lib/datos'
import { TOPE_LINEAS, type LineaRecepcion, type Pendiente, type ProductoDeLinea } from '../lib/tipos'
import { nombreUnidad } from './comun'

type Campo = 'cantidad' | 'lote'

// Alta y edición de una línea de recepción. Con Existencias, un producto con
// serie se recibe pegando una serie por renglón: cada una es una línea de 1, y
// reemplazan a la línea que todavía no tenía serie.
export default function FormLineaRecepcion({
  recepcionId,
  linea,
  lineas,
  pendientes,
  productos,
  unidades,
  existencias,
  onClose,
  onGuardado,
  onConflicto,
}: {
  recepcionId: string
  linea: LineaRecepcion | null
  lineas: LineaRecepcion[]
  pendientes: Pendiente[]
  productos: ProductoDeLinea[]
  unidades: Unidad[]
  existencias: boolean
  onClose: () => void
  onGuardado: () => void
  onConflicto: () => void
}) {
  const inicial = pendientes.find((p) => p.orden_linea_id === linea?.orden_linea_id) ?? pendientes.find((p) => Number(p.pendiente_base) > 0) ?? pendientes[0]
  const [ordenLinea, setOrdenLinea] = useState(inicial?.orden_linea_id ?? '')
  const [f, setF] = useState(() => ({
    unidad: linea?.unidad ?? inicial?.unidad_recibir ?? '',
    cantidad: paraCampo(linea?.cantidad ?? inicial?.cantidad_recibir),
    lote: linea?.lote_codigo ?? '',
    vence: linea?.lote_vencimiento ?? '',
    series: '',
  }))
  const original = useRef(JSON.stringify(f))
  const [errores, setErrores] = useState<Partial<Record<Campo, string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()
  // Un id por serie: un reintento no la repite
  const ids = useRef(new Map<string, string>())
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  const pendiente = pendientes.find((p) => p.orden_linea_id === ordenLinea)
  const producto = productos.find((p) => p.id === pendiente?.producto_id)
  // Lote y serie solo existen con Existencias
  const seguimiento = (existencias && pendiente?.producto_tipo === 'bien' ? producto?.seguimiento : undefined) ?? 'ninguno'
  const serie = seguimiento === 'serie'
  const variasSeries = serie && !linea?.lote_codigo
  const opcionesUnidad = [...new Set([pendiente?.unidad, producto?.unidad_base, f.unidad])].filter((u): u is string => !!u)

  function elegir(id: string) {
    const p = pendientes.find((x) => x.orden_linea_id === id)
    setOrdenLinea(id)
    setF({ unidad: p?.unidad_recibir ?? '', cantidad: paraCampo(p?.cantidad_recibir), lote: '', vence: '', series: '' })
  }

  async function enviar(e: FormEvent) {
    e.preventDefault()
    if (!pendiente) return
    const malos: typeof errores = {}
    const posicion = Math.max(0, ...lineas.map((l) => l.orden)) + 1
    // Las líneas sin serie de la misma línea de la orden se reemplazan
    const sinSerie = serie ? lineas.filter((l) => l.orden_linea_id === ordenLinea && !l.lote_codigo) : []
    let series: string[] = []
    let lote: string | null = null
    let cantidad = '1'
    if (variasSeries) {
      const r = leerSeries(f.series)
      series = r.series
      if (r.errores.length) malos.lote = r.errores.join(' ')
      else if (!series.length) malos.lote = 'Escribe una serie por renglón.'
      else if (lineas.length - sinSerie.length + series.length > TOPE_LINEAS) malos.lote = `Una recepción admite ${TOPE_LINEAS} líneas.`
    } else {
      const l = leerLote(f.lote)
      if (!l.ok) malos.lote = l.error
      else if (seguimiento !== 'ninguno' && !l.lote) malos.lote = serie ? 'Falta la serie.' : 'Falta el lote.'
      else lote = seguimiento === 'ninguno' ? null : l.lote
      if (!serie) {
        const n = leerDecimal(f.cantidad, ',')
        if (n === null || n.startsWith('-') || n === '0') malos.cantidad = 'Escribe una cantidad mayor que cero.'
        else cantidad = n
      }
    }
    setErrores(malos)
    if (Object.keys(malos).length) return

    setError(null)
    setGuardando(true)
    const vence = seguimiento !== 'ninguno' && f.vence ? f.vence : null
    try {
      if (variasSeries) {
        await crearLineasRecepcion(
          series.map((s, i) => {
            let id = ids.current.get(s)
            if (!id) ids.current.set(s, (id = crypto.randomUUID()))
            return {
              id,
              recepcion_id: recepcionId,
              orden_linea_id: ordenLinea,
              orden: posicion + i,
              unidad: producto?.unidad_base ?? f.unidad,
              cantidad: '1',
              lote_codigo: s,
              lote_vencimiento: vence,
            }
          }),
        )
        for (const l of sinSerie) await borrarLineaRecepcion(l.id)
      } else {
        const datos = { unidad: serie ? producto?.unidad_base ?? f.unidad : f.unidad, cantidad, lote_codigo: lote, lote_vencimiento: vence }
        if (linea) await editarLineaRecepcion(linea, datos)
        else await crearLineaRecepcion({ ...datos, id: alta.id(), recepcion_id: recepcionId, orden_linea_id: ordenLinea, orden: posicion })
        alta.renovar()
      }
      onGuardado()
    } catch (err) {
      if (esConflicto(err)) {
        onConflicto()
        return
      }
      setError(traducirError(err, { documento: 'recepcion', codigos: [pendiente.producto_codigo] }))
      setGuardando(false)
    }
  }

  const aviso = (k: Campo) =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  return (
    <Dialogo
      titulo={variasSeries ? 'Añadir series' : linea ? 'Editar línea' : 'Añadir línea'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify(f) !== original.current}
      guardando={guardando}
    >
      <div className="com-form">
        {linea ? (
          <strong>
            {linea.producto_codigo} · {linea.producto_nombre}
          </strong>
        ) : (
          <label>
            <span>Producto de la orden</span>
            <select value={ordenLinea} onChange={(e) => elegir(e.target.value)}>
              {pendientes.map((p) => (
                <option key={p.orden_linea_id} value={p.orden_linea_id}>
                  {p.producto_codigo} · {p.producto_nombre}
                </option>
              ))}
            </select>
          </label>
        )}
        {variasSeries ? (
          <label>
            <span>Series, una por renglón *</span>
            <textarea autoComplete="off" rows={6} placeholder="SN-0001" value={f.series} onChange={(e) => set('series', e.target.value)} />
            {aviso('lote')}
          </label>
        ) : (
          <>
            {!serie && (
              <>
                <label>
                  <span>Recibir ahora *</span>
                  <input autoComplete="off" inputMode="decimal" maxLength={20} placeholder="12" value={f.cantidad} onChange={(e) => set('cantidad', e.target.value)} />
                  {aviso('cantidad')}
                </label>
                <label>
                  <span>Unidad</span>
                  <select value={f.unidad} onChange={(e) => set('unidad', e.target.value)}>
                    {opcionesUnidad.map((u) => (
                      <option key={u} value={u}>
                        {nombreUnidad(unidades, u)}
                      </option>
                    ))}
                  </select>
                </label>
              </>
            )}
            {seguimiento !== 'ninguno' && (
              <label>
                <span>{serie ? 'Serie *' : 'Lote *'}</span>
                <input autoComplete="off" maxLength={40} placeholder={serie ? 'SN-0001' : 'L-001'} value={f.lote} onChange={(e) => set('lote', e.target.value)} />
                {aviso('lote')}
              </label>
            )}
          </>
        )}
        {seguimiento !== 'ninguno' && (
          <label>
            <span>Vence</span>
            <input autoComplete="off" type="date" value={f.vence} onChange={(e) => set('vence', e.target.value)} />
          </label>
        )}
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando || !pendiente}>
          {guardando ? 'Guardando…' : 'Guardar'}
        </button>
      </div>
    </Dialogo>
  )
}
