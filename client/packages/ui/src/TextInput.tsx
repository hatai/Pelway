/** @jsxImportSource octane */
export interface TextInputProps {
  id: string;
  label: string;
  value: string;
  onValueChange: (value: string) => void;
  multiline?: boolean;
  placeholder?: string;
  disabled?: boolean;
  invalid?: boolean;
}

export function TextInput({
  id,
  label,
  value,
  onValueChange,
  multiline = false,
  placeholder,
  disabled = false,
  invalid = false,
}: TextInputProps) {
  const shared = {
    id,
    class: "pw-input",
    value,
    placeholder,
    disabled,
    "aria-invalid": invalid ? true : undefined,
    onInput: (event: InputEvent) =>
      onValueChange((event.currentTarget as HTMLInputElement | HTMLTextAreaElement).value),
  };
  return (
    <div class="pw-field">
      <label class="pw-field-label" for={id}>
        {label}
      </label>
      {multiline ? <textarea rows={4} {...shared} /> : <input type="text" {...shared} />}
    </div>
  );
}
