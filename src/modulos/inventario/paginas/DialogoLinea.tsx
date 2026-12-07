import { useEffect, useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { leerConversiones } from '../../productos/lib/datos'
import { leerDecimal } from '../../productos/lib/numeros'
import type { Conversion, Unidad } from '../../productos/lib/tipos'
import { fmtCant, paraCampo } from '../lib/cantidades'
import { buscarBienes, crearLineas, editarLinea, guardarCostos, saldosPorLote, traducirError, type NuevaLinea } from '../lib/datos'
import { leerLote, leerSeries, ordenarLotes } from '../lib/lotes'
import type { CostoLinea, Documento, Linea, ProductoBasico, Saldo } from '../lib/tipos'
import { TOPE_LINEAS } from '../lib/tipos'
import { cortoUnidad, decimalesDe } from './comun'

/** Busca un bien por código o nombre (productos_buscar) y lo elige. */
function SelectorBien({ alElegir }: { alElegir: (p: ProductoBasico) => void }) {
  const [q, setQ] = useState('')
  const [lista, setLista] = useState<ProductoBasico[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    if (!q.trim()) {
      setLista(null)
      return
    }
    let vivo = true
    const t = setTimeout(() => {
      buscarBienes(q).then(
        (l) => {
          if (!vivo) return
          setLista(l)
          setError(null)
        },
        (e) => vivo && setError(traducirError(e)),
      )
    }, 250)
    return () => {
      vivo = false
      clearTimeout(t)
    }
  }, [q])
  return (
    <div className="inv-form">
      <label>
        <span>Producto *</span>
        <input
          autoComplete="off"
          type="search"
          data-foco
          placeholder="Código o nombre"
          value={q}
          onChange={(e) => setQ(e.target.value)}
          // Enter elige el primero en vez de enviar el formulario
          onKeyDown={(e) => {
            if (e.key !== 'Enter') return
            e.preventDefault()
            if (lista?.[0]) alElegir(lista[0])
          }}
        />
      </label>
      {error && (
        <p className="error small" role="alert">
          {error}
        </p>
      )}
      {lista && lista.length === 0 && <p className="small muted">Sin resultados.</p>}
      {lista && lista.length > 0 && (
        <ul className="inv-opciones">
          {lista.map((p) => (
            <li key={p.id}>
              <button type="button" className="btn-ghost" onClick={() => alElegir(p)}>
                {p.codigo} · {p.nombre}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

type Campo = 'producto' | 'cantidad' | 'lote' | 'costo'

// Alta y edición de una línea. En una entrada o un conteo, un producto con
// serie se añade pegando una serie por renglón; en salida y traslado el lote
// se elige entre los que hay en la bodega de origen.
export default function DialogoLinea({
  documento,
  linea,
  producto: inicial,
  costo,
  cuantas,
  orden,
  unidades,
  verCostos,
  moneda,
  onClose,
  onGuardado,
}: {
  documento: Documento
  linea: Linea | null
  producto: ProductoBasico | null
  costo: CostoLinea | null
  // Líneas que ya tiene el documento
  cuantas: number
  orden: number
  unidades: Unidad[]
  verCostos: boolean
  moneda: string
  onClose: () => void
  // `aviso`: la línea se guardó pero el costo no
  onGuardado: (aviso?: string) => void
}) {
  const tipo = documento.tipo
  const esConteo = tipo === 'conteo'
  const recibe = tipo === 'entrada' || esConteo
  const costoVigente = costo && linea && costo.unidad === linea.unidad && costo.producto_id === linea.producto_id
  const [producto, setProducto] = useState<ProductoBasico | null>(inicial)
  const [f, setF] = useState(() => ({
    unidad: linea?.unidad ?? inicial?.unidad_base ?? '',
    cantidad: linea && linea.contada ? paraCampo(linea.cantidad) : '',
    lote: linea?.lote_codigo ?? '',
    vence: linea?.lote_vencimiento ?? '',
    costo: costoVigente ? paraCampo(costo.costo_unitario) : '',
    series: '',
  }))
  const original = useRef(JSON.stringify(f))
  const [conversiones, setConversiones] = useState<Conversion[]>([])
  const [lotes, setLotes] = useState<Saldo[]>([])
  const [errores, setErrores] = useState<Partial<Record<Campo, string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  const seguimiento = producto?.seguimiento ?? 'ninguno'
  const serie = seguimiento === 'serie'
  const variasSeries = serie && !linea && recibe
  // El lote de lo que sale se elige entre lo que hay; el de lo que entra se escribe
  const eligeLote = tipo === 'salida' || tipo === 'traslado'
  const nombreLote = serie ? 'Serie' : 'Lote'
  const conCosto = verCostos && recibe

  useEffect(() => {
    if (!producto) return
    let vivo = true
    leerConversiones([producto.id]).then(
      (c) => vivo && setConversiones(c),
      (e) => vivo && setError(traducirError(e)),
    )
    if (producto.seguimiento !== 'ninguno' && tipo !== 'entrada') {
      saldosPorLote(producto.id, documento.bodega_id).then(
        (s) => vivo && setLotes(ordenarLotes(s.filter((x) => x.lote_codigo !== null))),
        (e) => vivo && setError(traducirError(e)),
      )
    }
    return () => {
      vivo = false
    }
  }, [producto, tipo, documento.bodega_id])

  function elegir(p: ProductoBasico) {
    setProducto(p)
    setLotes([])
    setF((x) => ({ ...x, unidad: p.unidad_base, lote: '', cantidad: p.seguimiento === 'serie' && !esConteo ? '1' : x.cantidad }))
  }

  const opcionesUnidad = producto ? [...new Set([producto.unidad_base, ...(serie ? [] : conversiones.map((c) => c.unidad)), f.unidad])].filter(Boolean) : []

  async function enviar(e: FormEvent) {
    e.preventDefault()
    const malos: typeof errores = {}
    if (!producto) {
      setErrores({ producto: 'Elige un producto.' })
      return
    }
    let series: string[] = []
    let lote: string | null = null
    let cantidad = '1'
    let contada = true
    if (variasSeries) {
      const r = leerSeries(f.series)
      series = r.series
      if (r.errores.length) malos.lote = r.errores.join(' ')
      else if (!series.length) malos.lote = 'Escribe una serie por renglón.'
      else if (cuantas + series.length > TOPE_LINEAS) malos.lote = `Un documento admite ${TOPE_LINEAS} líneas.`
    } else {
      const l = leerLote(f.lote)
      if (!l.ok) malos.lote = l.error
      else if (seguimiento !== 'ninguno' && !l.lote) malos.lote = `Falta ${serie ? 'la serie' : 'el lote'}.`
      else lote = seguimiento === 'ninguno' ? null : l.lote
      if (esConteo && f.cantidad.trim() === '') {
        // Sin escribir lo contado, la línea queda pendiente
        cantidad = '0'
        contada = false
      } else {
        const n = leerDecimal(f.cantidad, ',')
        if (n === null || n.startsWith('-') || (!esConteo && n === '0')) {
          malos.cantidad = esConteo ? 'Escribe cero o más.' : 'Escribe una cantidad mayor que cero.'
        } else cantidad = n
      }
    }
    let valorCosto: string | null = null
    if (conCosto && f.costo.trim()) {
      const n = leerDecimal(f.costo, ',')
      if (n === null || n.startsWith('-') || (n.split('.')[1] ?? '').length > 4) malos.costo = 'Costo no válido (hasta 4 decimales).'
      else valorCosto = n
    }
    setErrores(malos)
    if (Object.keys(malos).length) return

    setError(null)
    setGuardando(true)
    const base = {
      unidad: f.unidad,
      cantidad,
      lote_codigo: lote,
      lote_vencimiento: recibe && seguimiento !== 'ninguno' && f.vence ? f.vence : null,
      contada,
    }
    let ids: string[]
    try {
      if (linea) {
        ids = [(await editarLinea(linea, base)).id]
      } else {
        const fila: NuevaLinea = { ...base, documento_id: documento.id, orden, producto_id: producto.id }
        const filas = variasSeries ? series.map((s, i) => ({ ...fila, orden: orden + i, lote_codigo: s })) : [fila]
        ids = (await crearLineas(filas)).map((x) => x.id)
      }
    } catch (err) {
      setError(traducirError(err, { codigos: [producto.codigo] }))
      setGuardando(false)
      return
    }
    // Se escribe el costo puesto, o se quita el que había al dejarlo vacío
    if (conCosto && (valorCosto !== null || costoVigente)) {
      try {
        await guardarCostos(ids, valorCosto, !!costo)
      } catch (err) {
        onGuardado(`La línea se guardó, pero el costo no. ${traducirError(err)}`)
        return
      }
    }
    onGuardado()
  }

  const aviso = (k: Campo) =>
    errores[k] && (
      <span className="error small" role="alert">
        {errores[k]}
      </span>
    )

  const decimales = producto ? decimalesDe(unidades, producto.unidad_base) : 0
  const unidadBase = producto ? cortoUnidad(unidades, producto.unidad_base) : ''
  const etiquetaLote = (s: Saldo) =>
    `${s.lote_codigo} · ${fmtCant(s.cantidad, decimales)} ${unidadBase}${s.vencimiento ? ` · vence ${s.vencimiento}` : ''}`

  return (
    <Dialogo
      titulo={linea ? 'Editar línea' : serie && recibe ? 'Añadir series' : 'Añadir línea'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify(f) !== original.current}
      guardando={guardando}
      className="modal-ancho"
    >
      <div className="inv-form">
        {producto ? (
          <div className="inv-linea">
            <strong>
              {producto.codigo} · {producto.nombre}
            </strong>
            {!linea && (
              <button type="button" className="btn-ghost btn-small" onClick={() => setProducto(null)}>
                Cambiar
              </button>
            )}
          </div>
        ) : (
          <SelectorBien alElegir={elegir} />
        )}
        {aviso('producto')}

        {producto && (
          <>
            {variasSeries ? (
              <label>
                <span>Series, una por renglón *</span>
                <textarea autoComplete="off" rows={6} placeholder="SN-0001" value={f.series} onChange={(e) => set('series', e.target.value)} />
                {aviso('lote')}
              </label>
            ) : (
              <>
                <label>
                  <span>Unidad</span>
                  <select
                    value={f.unidad}
                    // El costo es por unidad de la línea: al cambiarla se escribe de nuevo
                    onChange={(e) => setF((x) => ({ ...x, unidad: e.target.value, costo: '' }))}
                  >
                    {opcionesUnidad.map((u) => (
                      <option key={u} value={u}>
                        {unidades.find((x) => x.clave === u)?.nombre ?? u}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  <span>{esConteo ? 'Contada' : 'Cantidad *'}</span>
                  <input autoComplete="off" inputMode="decimal" maxLength={20} placeholder="12" value={f.cantidad} onChange={(e) => set('cantidad', e.target.value)} />
                  {aviso('cantidad')}
                </label>
                {seguimiento !== 'ninguno' && (
                  <label>
                    <span>{nombreLote} *</span>
                    {eligeLote ? (
                      <select value={f.lote} onChange={(e) => set('lote', e.target.value)}>
                        <option value="">Elegir…</option>
                        {f.lote && !lotes.some((s) => s.lote_codigo === f.lote) && <option value={f.lote}>{f.lote}</option>}
                        {lotes.map((s) => (
                          <option key={s.lote_id} value={s.lote_codigo ?? ''}>
                            {etiquetaLote(s)}
                          </option>
                        ))}
                      </select>
                    ) : (
                      <input
                        autoComplete="off"
                        maxLength={40}
                        placeholder={serie ? 'SN-0001' : 'L-001'}
                        list={esConteo ? 'inv-lotes' : undefined}
                        value={f.lote}
                        onChange={(e) => set('lote', e.target.value)}
                      />
                    )}
                    {aviso('lote')}
                  </label>
                )}
                {esConteo && (
                  <datalist id="inv-lotes">
                    {lotes.map((s) => (
                      <option key={s.lote_id} value={s.lote_codigo ?? ''}>
                        {etiquetaLote(s)}
                      </option>
                    ))}
                  </datalist>
                )}
              </>
            )}
            {recibe && seguimiento !== 'ninguno' && (
              <label>
                <span>Vence</span>
                <input autoComplete="off" type="date" value={f.vence} onChange={(e) => set('vence', e.target.value)} />
              </label>
            )}
            {conCosto && (
              <label>
                <span>
                  Costo unitario ({moneda}
                  {f.unidad ? ` por ${cortoUnidad(unidades, f.unidad)}` : ''})
                </span>
                <input autoComplete="off" inputMode="decimal" maxLength={20} placeholder="1.250,5" value={f.costo} onChange={(e) => set('costo', e.target.value)} />
                {aviso('costo')}
              </label>
            )}
          </>
        )}
        {error && (
          <p className="error" role="alert">
            {error}
          </p>
        )}
      </div>
      <div className="form-actions">
        <BotonCancelar />
        <button type="submit" className="btn-primary" disabled={guardando || !producto}>
          {guardando ? 'Guardando…' : 'Guardar'}
        </button>
      </div>
    </Dialogo>
  )
}
