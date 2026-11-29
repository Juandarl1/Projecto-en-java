import { cloneElement, useId } from 'react'

// Reutiliza la etiqueta y el estilo de los campos del formulario de facturas.
export default function Field({ id: providedId, label, value, onChange, placeholder, type = 'text', disabled = false, children }) {
  const generatedId = useId()
  const id = providedId || generatedId
  const control = children
    ? cloneElement(children, { id })
    : <input id={id} type={type} value={value} onChange={(event) => onChange(event.target.value)} placeholder={placeholder} disabled={disabled} />

  return <div className="field"><label htmlFor={id}>{label}</label>{control}</div>
}
