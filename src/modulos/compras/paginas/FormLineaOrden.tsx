import { useEffect, useRef, useState, type FormEvent } from 'react'
import Dialogo, { BotonCancelar } from '../../../components/Dialogo'
import { useIdAlta } from '../../../lib/idAlta'
import { paraCampo } from '../../inventario/lib/cantidades'
import { buscarProductos, leerConversiones } from '../../productos/lib/datos'
import { FILTROS_VACIOS } from '../../productos/lib/filtros'
import { leerDecimal } from '../../productos/lib/numeros'
import type { ClaseImpuesto, Conversion, Unidad } from '../../productos/lib/tipos'
import { textoClase } from '../../productos/lib/vistas'
import { crearLineaOrden, editarLineaOrden, esConflicto, traducirError } from '../lib/datos'
import { subtotalLinea } from '../lib/totales'
import type { LineaOrden, ProductoDeLinea } from '../lib/tipos'
import { cortoUnidad, dinero, nombreUnidad } from './comun'

/** Busca un producto de los que se compran (productos_buscar). */
function SelectorProducto({ alElegir }: { alElegir: (p: ProductoDeLinea) => void }) {
  const [q, setQ] = useState('')
  const [lista, setLista] = useState<ProductoDeLinea[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    if (!q.trim()) {
      setLista(null)
      return
    }
    let vivo = true
    const t = setTimeout(() => {
      buscarProductos({ ...FILTROS_VACIOS, q, uso: 'compra' }, 0, 8).then(
        (r) => {
          if (!vivo) return
          setLista(r.filas)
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
    <div className="com-form">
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
        <ul className="com-opciones">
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

type Campo = 'producto' | 'cantidad' | 'precio'

/** Alta y edición de una línea de la orden. */
export default function FormLineaOrden({
  ordenId,
  posicion,
  linea,
  producto: inicial,
  unidades,
  clases,
  moneda,
  onClose,
  onGuardado,
  onConflicto,
}: {
  ordenId: string
  posicion: number
  linea: LineaOrden | null
  producto: ProductoDeLinea | null
  unidades: Unidad[]
  clases: ClaseImpuesto[]
  moneda: string
  onClose: () => void
  onGuardado: () => void
  onConflicto: () => void
}) {
  const [producto, setProducto] = useState<ProductoDeLinea | null>(inicial)
  const [f, setF] = useState(() => ({
    unidad: linea?.unidad ?? '',
    cantidad: linea ? paraCampo(linea.cantidad) : '',
    precio: linea ? paraCampo(linea.precio_unitario) : '',
    impuesto: linea?.impuesto ?? '',
    notas: linea?.notas ?? '',
  }))
  const original = useRef(JSON.stringify(f))
  const [conversiones, setConversiones] = useState<Conversion[]>([])
  const [errores, setErrores] = useState<Partial<Record<Campo, string>>>({})
  const [error, setError] = useState<string | null>(null)
  const [guardando, setGuardando] = useState(false)
  const alta = useIdAlta()
  const set = (k: keyof typeof f, v: string) => setF((x) => ({ ...x, [k]: v }))

  useEffect(() => {
    setConversiones([])
    if (!producto) return
    let vivo = true
    leerConversiones([producto.id]).then(
      (c) => vivo && setConversiones(c),
      (e) => vivo && setError(traducirError(e)),
    )
    return () => {
      vivo = false
    }
  }, [producto])

  function elegir(p: ProductoDeLinea) {
    setProducto(p)
    // Unidad base y la clase de impuesto del producto
    setF((x) => ({ ...x, unidad: p.unidad_base, impuesto: p.impuesto }))
  }

  const archivada = (clave: string) => !!unidades.find((u) => u.clave === clave)?.archivado_en
  const opcionesUnidad = producto
    ? [...new Set([producto.unidad_base, ...conversiones.map((c) => c.unidad).filter((u) => !archivada(u)), f.unidad])].filter(Boolean)
    : []
  const opcionesClase = clases.filter((c) => !c.archivado_en || c.clave === linea?.impuesto || c.clave === producto?.impuesto)
  const cantidad = leerDecimal(f.cantidad, ',')
  const valor = f.precio.trim() ? leerDecimal(f.precio, ',') : null
  const subtotal = cantidad && valor ? subtotalLinea(cantidad, valor) : null

  async function enviar(e: FormEvent) {
    e.preventDefault()
    if (!producto) {
      setErrores({ producto: 'Elige un producto.' })
      return
    }
    const malos: typeof errores = {}
    if (cantidad === null || cantidad.startsWith('-') || cantidad === '0') malos.cantidad = 'Escribe una cantidad mayor que cero.'
    if (f.precio.trim() && (valor === null || valor.startsWith('-') || (valor.split('.')[1] ?? '').length > 4)) {
      malos.precio = 'Precio no válido (hasta 4 decimales).'
    }
    setErrores(malos)
    if (Object.keys(malos).length || cantidad === null) return
    setError(null)
    setGuardando(true)
    const datos = {
      unidad: f.unidad,
      cantidad,
      precio_unitario: valor,
      impuesto: f.impuesto || null,
      notas: f.notas.trim() || null,
    }
    try {
      if (linea) await editarLineaOrden(linea, datos)
      else await crearLineaOrden(alta.id(), { ...datos, orden_id: ordenId, orden: posicion, producto_id: producto.id })
      alta.renovar()
      onGuardado()
    } catch (err) {
      if (esConflicto(err)) {
        onConflicto()
        return
      }
      setError(traducirError(err, { documento: 'orden', codigos: [producto.codigo] }))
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
      titulo={linea ? 'Editar línea' : 'Añadir línea'}
      onClose={onClose}
      onSubmit={enviar}
      sucio={() => JSON.stringify(f) !== original.current}
      guardando={guardando}
      className="modal-ancho"
    >
      <div className="com-form">
        {producto ? (
          <div className="com-linea">
            <strong>
              {producto.codigo} · {producto.nombre}
            </strong>
            {!linea && (
              <button type="button" className="btn-ghost btn-small" onClick={() => setProducto(null)}>
                Cambiar producto
              </button>
            )}
          </div>
        ) : (
          <SelectorProducto alElegir={elegir} />
        )}
        {aviso('producto')}

        {producto && (
          <>
            <label>
              <span>Unidad</span>
              {/* El precio es por unidad de la línea: al cambiarla se escribe de nuevo */}
              <select value={f.unidad} onChange={(e) => setF((x) => ({ ...x, unidad: e.target.value, precio: '' }))}>
                {opcionesUnidad.map((u) => (
                  <option key={u} value={u}>
                    {nombreUnidad(unidades, u)}
                  </option>
                ))}
              </select>
            </label>
            <label>
              <span>Cantidad *</span>
              <input autoComplete="off" inputMode="decimal" maxLength={20} placeholder="12" value={f.cantidad} onChange={(e) => set('cantidad', e.target.value)} />
              {aviso('cantidad')}
            </label>
            <label>
              <span>
                Precio unitario sin IVA ({moneda}
                {f.unidad ? ` por ${cortoUnidad(unidades, f.unidad)}` : ''})
              </span>
              <input autoComplete="off" inputMode="decimal" maxLength={20} placeholder="1.250,5" value={f.precio} onChange={(e) => set('precio', e.target.value)} />
              {aviso('precio')}
            </label>
            <label>
              <span>Impuesto</span>
              <select value={f.impuesto} onChange={(e) => set('impuesto', e.target.value)}>
                {opcionesClase.map((c) => (
                  <option key={c.clave} value={c.clave}>
                    {textoClase(c, c.clave)}
                  </option>
                ))}
              </select>
            </label>
            <label>
              <span>Notas</span>
              <textarea autoComplete="off" maxLength={500} rows={2} value={f.notas} onChange={(e) => set('notas', e.target.value)} />
            </label>
            <p className="com-linea">
              <span className="muted">Subtotal</span>
              <strong>{dinero(subtotal, moneda)}</strong>
            </p>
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
