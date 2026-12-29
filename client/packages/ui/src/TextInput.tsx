/** @jsxImportSource octane */
export interface TextInputProps {
  id: string;
  label: string;
  value: string;
  onValueChange: (value: string) => void;
  multiline?: boolean;
  placeholder?: string;
  disabled?: boolean;
  /** 書けなくするが、フォーカスは残す。 */
  readOnly?: boolean;
  invalid?: boolean;
  /** `multiline` で要素の種類が変わるので、どちらも受け取れる関数で渡す。 */
  ref?: (element: HTMLInputElement | HTMLTextAreaElement | null) => void;
}

export function TextInput({
  id,
  label,
  value,
  onValueChange,
  multiline = false,
  placeholder,
  disabled = false,
  readOnly = false,
  invalid = false,
  ref,
}: TextInputProps) {
  const shared = {
    id,
    class: "pw-input",
    value,
    placeholder,
    disabled,
    readOnly,
    ref,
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
