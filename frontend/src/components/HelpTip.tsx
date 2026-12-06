import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { openWindow } from "../desktop";
import { HELP_TOPICS, type HelpContent, type HelpTopicId } from "../helpTopics";

type Props = { label?: string } & ({ topic: HelpTopicId; content?: never } | { content: HelpContent; topic?: never });

/** Where the guide's link points: `#/help/<doc>/<heading id or its start>`. */
function guideRoute(c: HelpContent) {
  if (!c.guide) return null;
  const [doc, anchor] = c.guide;
  return `#/help/${doc}${anchor ? `/${encodeURIComponent(anchor)}` : ""}`;
}

/** A small "?" next to a function. Clicking it opens a card that says what the function does and how
 * to operate it, step by step, with a link to the full section of the guide. Esc, a click elsewhere or
 * the ✕ closes it. It is a span, not a button, so it can sit inside a <label> or a <summary> without
 * taking over their clicks. */
export function HelpTip(props: Props) {
  const c: HelpContent = props.topic ? HELP_TOPICS[props.topic] : props.content!;
  const [open, setOpen] = useState(false);
  const icon = useRef<HTMLSpanElement>(null);
  const card = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState<{ left: number; top: number; maxHeight: number } | null>(null);

  // Below the icon when the card fits there, otherwise above it, otherwise on the side with more room
  // (the card then scrolls). Re-placed when a panel scrolls or the window resizes, and closed once the
  // icon itself has scrolled out of sight.
  const place = useCallback(() => {
    if (!icon.current || !card.current) return;
    const r = icon.current.getBoundingClientRect();
    if (r.bottom < 0 || r.top > window.innerHeight || (r.width === 0 && r.height === 0)) {
      setOpen(false);
      return;
    }
    const margin = 8;
    const gap = 6;
    const w = card.current.offsetWidth;
    const h = card.current.scrollHeight;
    const below = window.innerHeight - r.bottom - gap - margin;
    const above = r.top - gap - margin;
    let left = r.left + r.width / 2 - w / 2;
    left = Math.max(margin, Math.min(left, window.innerWidth - w - margin));
    if (h <= below || below >= above) {
      setPos({ left, top: r.bottom + gap, maxHeight: below });
    } else {
      const maxHeight = Math.min(h, above);
      setPos({ left, top: r.top - gap - maxHeight, maxHeight });
    }
  }, []);

  useLayoutEffect(() => {
    if (open) place();
  }, [open, place]);

  useEffect(() => {
    if (!open) return;
    const away = (e: MouseEvent) => {
      const t = e.target as Node;
      if (!card.current?.contains(t) && !icon.current?.contains(t)) setOpen(false);
    };
    const esc = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        setOpen(false);
      }
    };
    const moved = (e: Event) => {
      if (!card.current?.contains(e.target as Node)) place();
    };
    window.addEventListener("mousedown", away);
    window.addEventListener("keydown", esc, true);
    window.addEventListener("scroll", moved, true);
    window.addEventListener("resize", moved);
    return () => {
      window.removeEventListener("mousedown", away);
      window.removeEventListener("keydown", esc, true);
      window.removeEventListener("scroll", moved, true);
      window.removeEventListener("resize", moved);
    };
  }, [open, place]);

  const toggle = (e: React.SyntheticEvent) => {
    // Keep the click from toggling a <details>, selecting a row or focusing a <label>'s input.
    e.preventDefault();
    e.stopPropagation();
    setPos(null);
    setOpen((o) => !o);
  };
  const route = guideRoute(c);
  const name = props.label ?? c.title;

  return (
    <>
      <span
        ref={icon}
        role="button"
        tabIndex={0}
        className={`help-tip${open ? " open" : ""}`}
        aria-label={`Help: ${name}`}
        aria-expanded={open}
        title={`How to use ${name}`}
        onClick={toggle}
        onMouseDown={(e) => e.stopPropagation()}
        onKeyDown={(e) => (e.key === "Enter" || e.key === " ") && toggle(e)}
      >
        ?
      </span>
      {open &&
        createPortal(
          <div
            ref={card}
            className="help-card"
            role="dialog"
            aria-label={`Help: ${name}`}
            style={pos ? { left: pos.left, top: pos.top, maxHeight: Math.min(pos.maxHeight, 560) } : { left: -9999, top: 0 }}
            onClick={(e) => e.stopPropagation()}
            onMouseDown={(e) => e.stopPropagation()}
          >
            <div className="help-card-title">
              <span>{c.title}</span>
              <span className="spacer" />
              <button className="icon" onClick={() => setOpen(false)} title="Close (Esc)">✕</button>
            </div>
            <div className="help-card-body">
              {c.what && <p>{c.what}</p>}
              {c.steps && c.steps.length > 0 && (
                <>
                  <div className="help-card-head">How to use it</div>
                  <ol>
                    {c.steps.map((s, i) => (
                      <li key={i}>{s}</li>
                    ))}
                  </ol>
                </>
              )}
              {c.tips && c.tips.length > 0 && (
                <>
                  <div className="help-card-head">Good to know</div>
                  <ul>
                    {c.tips.map((s, i) => (
                      <li key={i}>{s}</li>
                    ))}
                  </ul>
                </>
              )}
              {c.params && c.params.length > 0 && (
                <>
                  <div className="help-card-head">Settings</div>
                  <dl className="help-card-params">
                    {c.params.map(([k, v]) => (
                      <div key={k}>
                        <dt>{k}</dt>
                        {v && <dd>{v}</dd>}
                      </div>
                    ))}
                  </dl>
                </>
              )}
              {c.reference && <p className="muted small">Method: {c.reference}</p>}
            </div>
            {route && (
              <div className="help-card-foot">
                <button
                  className="link"
                  onClick={() => {
                    setOpen(false);
                    openWindow(route, "Lucida help");
                  }}
                >
                  {c.guideLabel ?? "Read more in the user manual"} ↗
                </button>
              </div>
            )}
          </div>,
          document.body,
        )}
    </>
  );
}
