import { isBoxParam } from "../crop";
import type { ParamSchema } from "../types";
import { HelpTip } from "./HelpTip";

interface Props {
  params: ParamSchema[];
  values: Record<string, unknown>;
  onChange: (name: string, value: unknown) => void;
  onPick?: (param: ParamSchema) => void;
  picking?: string | null;
  disabled?: boolean;
  /** Hides settings that do not apply to the current choices (e.g. zoom settings for an arrow). */
  shown?: (name: string) => boolean;
}

export function ParamForm({ params, values, onChange, onPick, picking, disabled, shown }: Props) {
  if (!params.length) return null;
  return (
    <div className="params">
      {params.filter((p) => !shown || shown(p.name)).map((p) => {
        const v = values[p.name] ?? p.default;
        return (
          <label key={p.name} className="param" title={p.help}>
            <span className="param-label">
              {p.label}
              <HelpTip label={p.label} content={{ title: p.label, what: p.help || undefined, steps: paramSteps(p) }} />
            </span>
            {renderInput(p, v, onChange, onPick, picking === p.name, disabled)}
          </label>
        );
      })}
    </div>
  );
}

/** How to set a parameter, by its kind of control. */
function paramSteps(p: ParamSchema): string[] {
  switch (p.type) {
    case "float":
    case "int":
      return [
        `Drag the slider or type a number${p.min !== undefined && p.max !== undefined ? ` from ${p.min} to ${p.max}` : ""}.`,
        "The preview updates as you change it; a slider drag counts as one edit for undo.",
      ];
    case "bool":
      return ["Tick the box to turn it on, untick to turn it off."];
    case "choice":
      return [`Choose one of: ${(p.choices ?? []).map((c) => c.replace(/_/g, " ")).join(", ")}.`];
    case "points":
      return isBoxParam(p)
        ? ["Click Mark area, then drag a box on the image. Esc cancels.", "Mark again to replace it."]
        : [
            `Click Pick on image, then click on the viewer${p.count ? ` (${p.count} points; picking stops by itself)` : "; press Esc when done"}.`,
            "Clear removes the points.",
          ];
    default:
      return ["Type the value."];
  }
}

function renderInput(
  p: ParamSchema,
  v: unknown,
  onChange: Props["onChange"],
  onPick: Props["onPick"],
  isPicking: boolean,
  disabled?: boolean,
) {
  switch (p.type) {
    case "float":
    case "int": {
      const num = Number(v);
      const step = p.step ?? (p.type === "int" ? 1 : 0.01);
      const hasRange = p.min !== undefined && p.max !== undefined;
      const parse = (s: string) => (p.type === "int" ? parseInt(s, 10) : parseFloat(s));
      return (
        <span className="param-number">
          {hasRange && (
            <input
              type="range"
              min={p.min}
              max={p.max}
              step={step}
              value={num}
              disabled={disabled}
              onChange={(e) => onChange(p.name, parse(e.target.value))}
            />
          )}
          <input
            type="number"
            min={p.min}
            max={p.max}
            step={step}
            value={Number.isFinite(num) ? num : ""}
            disabled={disabled}
            onChange={(e) => {
              const n = parse(e.target.value);
              if (Number.isFinite(n)) onChange(p.name, n);
            }}
          />
        </span>
      );
    }
    case "bool":
      return <input type="checkbox" checked={Boolean(v)} disabled={disabled} onChange={(e) => onChange(p.name, e.target.checked)} />;
    case "choice":
      return (
        <select value={String(v)} disabled={disabled} onChange={(e) => onChange(p.name, e.target.value)}>
          {p.choices?.map((c) => (
            <option key={c} value={c}>
              {c.replace(/_/g, " ")}
            </option>
          ))}
        </select>
      );
    case "points": {
      const pts = (v as number[][]) ?? [];
      const box = isBoxParam(p);
      return (
        <span className="param-points">
          <code>{pts.length ? pts.map(([x, y]) => `(${x}, ${y})`).join(" ") : "none"}</code>
          {onPick && (
            <button type="button" className={isPicking ? "active" : ""} disabled={disabled} onClick={(e) => { e.preventDefault(); onPick(p); }}>
              {isPicking ? (box ? "Drag a box… (Esc)" : "Picking… (Esc)") : box ? "Mark area" : "Pick on image"}
            </button>
          )}
          {pts.length > 0 && !p.count && (
            <button type="button" disabled={disabled} onClick={(e) => { e.preventDefault(); onChange(p.name, []); }}>
              Clear
            </button>
          )}
        </span>
      );
    }
    default:
      return <input type="text" value={String(v ?? "")} disabled={disabled} onChange={(e) => onChange(p.name, e.target.value)} />;
  }
}
