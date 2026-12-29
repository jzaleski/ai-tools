import { Plugin } from "@opencode/plugin";

// Region markers used in catalog display names, e.g. "Claude Sonnet 5.5 (Global)".
const REGION_SUFFIX = /\s*\((?:Global|US|EU|AU|JP|India|APAC|CA|UK)\)\s*$/;

function createProviderLookup(record) {
  const exact = new Map();
  const lower = new Map();
  for (const [key, value] of Object.entries(record ?? {})) {
    exact.set(key, value);
    const keyLower = key.toLowerCase();
    if (!lower.has(keyLower)) {
      lower.set(keyLower, value);
    }
  }

  return (providerID, canonicalID) => {
    if (exact.has(providerID)) return exact.get(providerID);
    const providerLower = providerID.toLowerCase();
    if (lower.has(providerLower)) return lower.get(providerLower);

    if (canonicalID) {
      if (exact.has(canonicalID)) return exact.get(canonicalID);
      const canonicalLower = canonicalID.toLowerCase();
      if (lower.has(canonicalLower)) return lower.get(canonicalLower);
    }
    return undefined;
  };
}

/**
 * model-curator: curates the model picker.
 *
 * Options (all optional):
 *   allowlists   { [providerID]: modelID[] }  Only these models are kept for
 *                                             the provider. Lookup checks the
 *                                             provider ID (exact, then
 *                                             case-insensitive) and falls back
 *                                             to its canonical provider if
 *                                             configured; otherwise all models
 *                                             are kept.
 *   excludedProviders  string[]               Removes every model for the
 *                                             listed provider IDs (matched
 *                                             case-insensitively). This keeps
 *                                             a canonical catalog available
 *                                             for inheritance without showing
 *                                             the canonical provider itself.
 *   labels       { [providerID]: string }     Appends " [label]" to the
 *                                             display name of that provider's
 *                                             models, e.g. "Claude Opus 5.5
 *                                             [Vertex AI]". Lookup checks the
 *                                             provider ID (exact, then
 *                                             case-insensitive) and falls back
 *                                             to its canonical provider.
 *   alphabetize  boolean (default true)       Orders the picker by display
 *                                             name instead of newest-first.
 *   stripRegion  boolean (default false)      Removes a trailing region
 *                                             marker such as "(Global)" or
 *                                             "(US)" from display names, e.g.
 *                                             for Bedrock cross-region
 *                                             inference profiles. Allowlisting
 *                                             two regions of the same model
 *                                             then yields identical names.
 *
 * Canonical providers: any active provider declaring "canonical" automatically
 * inherits missing models from the canonical provider's catalog so allowlists
 * and labels work without duplicating model maps in opencode.json.
 *
 * Caveat for models defined in opencode.json: OpenCode re-applies a config
 * model's "name" in its own model transform, which runs after this plugin's,
 * so a configured "name" always wins and the label is lost. Omit "name" on
 * config models you want labeled (the display name then defaults to the model
 * ID), or write the label into the name yourself.
 */
export default Plugin.define({
  id: "model-curator",

  async setup(ctx) {
    const getAllowlist = createProviderLookup(ctx.options.allowlists);
    const excludedProviders = new Set(
      (ctx.options.excludedProviders ?? []).map((id) => String(id).toLowerCase()),
    );
    const getLabel = createProviderLookup(ctx.options.labels);
    const alphabetize = ctx.options.alphabetize ?? true;
    const stripRegion = ctx.options.stripRegion === true;

    // OpenCode orders models newest-first, so alphabetical order is expressed
    // as synthetic release times counting down from one stable base.
    const sortBase = Date.now();

    await ctx.model.transform((editor) => {
      const canonicalByProvider = new Map();

      for (const rec of editor.provider.list()) {
        const canonicalID = rec.provider.canonical;
        if (!canonicalID) continue;

        canonicalByProvider.set(rec.provider.id, canonicalID);

        const canonical = editor.provider.get(canonicalID);
        if (!canonical) continue;

        for (const src of canonical.models.values()) {
          if (editor.get(rec.provider.id, src.id)) continue;

          editor.update(rec.provider.id, src.id, (draft) => {
            Object.assign(draft, structuredClone(src), {
              id: src.id,
              providerID: rec.provider.id,
            });
          });
        }
      }

      for (const model of editor.list()) {
        if (excludedProviders.has(model.providerID.toLowerCase())) {
          editor.remove(model.providerID, model.id);
          continue;
        }

        const canonicalID = canonicalByProvider.get(model.providerID);
        const allowed = getAllowlist(model.providerID, canonicalID);
        if (Array.isArray(allowed) && !allowed.includes(model.id)) {
          editor.remove(model.providerID, model.id);
          continue;
        }

        const label = getLabel(model.providerID, canonicalID);
        if (stripRegion || label) {
          editor.update(model.providerID, model.id, (draft) => {
            let nextName = draft.name ?? draft.id;
            if (stripRegion) nextName = nextName.replace(REGION_SUFFIX, "");
            if (label && !nextName.endsWith(` [${label}]`)) {
              nextName = `${nextName} [${label}]`;
            }
            draft.name = nextName;
          });
        }
      }

      if (!alphabetize) return;

      editor
        .list()
        .map(({ providerID, id, name }) => ({
          providerID,
          id,
          name: name ?? id,
        }))
        .sort(
          (a, b) =>
            a.name.localeCompare(b.name, "en", { numeric: true, sensitivity: "base" }) ||
            a.providerID.localeCompare(b.providerID) ||
            a.id.localeCompare(b.id),
        )
        .forEach(({ providerID, id }, index) => {
          editor.update(providerID, id, (draft) => {
            draft.time ??= {};
            draft.time.released = sortBase - index * 60_000;
          });
        });
    });
  },
});
