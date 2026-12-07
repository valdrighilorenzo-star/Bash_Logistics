import { Route, Routes } from 'react-router'
import './terceros.css'
import FichaTercero from './paginas/FichaTercero'
import Terceros from './paginas/Terceros'

// Rutas relativas a /terceros/*
export default function RutasTerceros() {
  return (
    <Routes>
      <Route index element={<Terceros />} />
      <Route path=":id" element={<FichaTercero />} />
    </Routes>
  )
}
