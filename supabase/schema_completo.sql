-- ============================================================
-- EVOLVIA FATTURAZIONE — Schema completo (ricostruzione da zero)
--
-- Consolida le migration 001 → 011 e lo stato attuale del codice
-- (hooks, form, Dashboard, Fiscale, Report, Impostazioni, wizard
-- fatture entrata). Da eseguire UNA volta nell'editor SQL di un
-- progetto Supabase nuovo. È idempotente: può essere rilanciato.
--
-- Sicurezza: RLS attiva su tutte le tabelle. Lettura e scrittura
-- consentite SOLO al ruolo `authenticated`; nessun accesso per `anon`.
-- ============================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================================
-- 1. AGENTI
-- Usata da: useAgenti, AgenteForm, Agenti, Step2QuoteAgenti,
--           join agenti(nome, cognome) in useFattureEntrata/useReport
-- ============================================================
CREATE TABLE IF NOT EXISTS public.agenti (
  id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nome                   TEXT NOT NULL,
  cognome                TEXT NOT NULL,
  codice_fiscale         TEXT,
  iban                   TEXT,
  percentuale_trattenuta NUMERIC(5,2) NOT NULL DEFAULT 10,
  attivo                 BOOLEAN DEFAULT true,
  created_at             TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 2. FATTURE ENTRATA
-- Usata da: useFattureEntrata, WizardFatturaEntrata (Step1),
--           useDashboard, useFiscale, useReport, FattureEntrata
-- Colonne aggiunte dopo la 001: descrizione (007), pagata (010),
--   ritenuta_acconto, ndc_numero, ndc_importo, data_pagamento (011)
-- ============================================================
CREATE TABLE IF NOT EXISTS public.fatture_entrata (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  data             DATE NOT NULL,
  data_pagamento   DATE,
  numero_fattura   TEXT,
  cliente          TEXT NOT NULL,
  descrizione      TEXT,
  imponibile       NUMERIC(12,2) NOT NULL,
  iva_pct          NUMERIC(5,2) NOT NULL DEFAULT 22,
  totale_lordo     NUMERIC(12,2) GENERATED ALWAYS AS (imponibile * (1 + iva_pct / 100)) STORED,
  ritenuta_acconto NUMERIC(12,2) DEFAULT 0,
  ndc_numero       TEXT,
  ndc_importo      NUMERIC(12,2) DEFAULT 0,
  pagata           BOOLEAN DEFAULT false,
  note             TEXT,
  created_at       TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 3. FATTURE ENTRATA — QUOTE SOCI
-- Usata da: useFattureEntrata (_writeChildren), Step4QuoteSoci,
--           useDashboard, useReport
-- ============================================================
CREATE TABLE IF NOT EXISTS public.fatture_entrata_quote_soci (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  fattura_id UUID NOT NULL REFERENCES public.fatture_entrata(id) ON DELETE CASCADE,
  socio      TEXT NOT NULL CHECK (socio IN ('riccardo', 'mattia', 'sergio')),
  importo    NUMERIC(12,2) NOT NULL,
  UNIQUE (fattura_id, socio)
);

-- ============================================================
-- 4. FATTURE ENTRATA — QUOTE AGENTI
-- Modello semplificato dalla 008: solo importo_girato (colonna semplice).
-- Usata da: useFattureEntrata, Step2QuoteAgenti, useReport
-- ============================================================
CREATE TABLE IF NOT EXISTS public.fatture_entrata_quote_agenti (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  fattura_id     UUID NOT NULL REFERENCES public.fatture_entrata(id) ON DELETE CASCADE,
  agente_id      UUID REFERENCES public.agenti(id),
  importo_girato NUMERIC(12,2) NOT NULL DEFAULT 0
);

-- ============================================================
-- 5. SPESE
-- Usata da: useSpese, SpeseForm, useDashboard, useFiscale, useReport
-- Colonne aggiunte dopo la 001: ritenuta_acconto, contributo_albo,
--   contributo_albo_nome (002), escludi_da_residuo + trigger (006)
-- ============================================================
CREATE TABLE IF NOT EXISTS public.spese (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  data_documento       DATE NOT NULL,
  data_pagamento       DATE,
  numero_documento     TEXT,
  fornitore            TEXT NOT NULL,
  descrizione          TEXT,
  categoria            TEXT NOT NULL,
  importo              NUMERIC(12,2) NOT NULL,
  mese                 INT,
  anno                 INT,
  banca                TEXT,
  link_drive           TEXT,
  pagata               BOOLEAN DEFAULT false,
  nota_di_credito      BOOLEAN DEFAULT false,
  iva_pct              NUMERIC(5,2) DEFAULT 22,
  iva_personalizzata   BOOLEAN DEFAULT false,
  iva_importo          NUMERIC(12,2) DEFAULT 0,
  ripartizione_tipo    TEXT NOT NULL DEFAULT 'uguale' CHECK (ripartizione_tipo IN ('uguale', 'custom')),
  ritenuta_acconto     NUMERIC(12,2) DEFAULT 0,
  contributo_albo      NUMERIC(12,2) DEFAULT 0,
  contributo_albo_nome TEXT,
  escludi_da_residuo   BOOLEAN NOT NULL DEFAULT false,
  note                 TEXT,
  created_at           TIMESTAMPTZ DEFAULT now()
);

-- Trigger: escludi_da_residuo = true per la categoria 'Commissione agente/rete'
-- (già detratta dall'imponibile in fattura entrata).
CREATE OR REPLACE FUNCTION public.trg_spese_escludi_da_residuo()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.escludi_da_residuo := (NEW.categoria = 'Commissione agente/rete');
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS set_escludi_da_residuo ON public.spese;
CREATE TRIGGER set_escludi_da_residuo
  BEFORE INSERT OR UPDATE OF categoria ON public.spese
  FOR EACH ROW EXECUTE FUNCTION public.trg_spese_escludi_da_residuo();

-- ============================================================
-- 6. SPESE — QUOTE SOCI
-- Usata da: useSpese (_buildQuoteRows), useDashboard, useReport
-- ============================================================
CREATE TABLE IF NOT EXISTS public.spese_quote_soci (
  id       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  spesa_id UUID NOT NULL REFERENCES public.spese(id) ON DELETE CASCADE,
  socio    TEXT NOT NULL CHECK (socio IN ('riccardo', 'mattia', 'sergio')),
  importo  NUMERIC(12,2) NOT NULL,
  UNIQUE (spesa_id, socio)
);

-- ============================================================
-- 7. FATTURE SOCI
-- Usata da: useFattureSoci, FatturaSocioForm, FattureSoci,
--           useDashboard, useFiscale, useReport
-- Colonne aggiunte dopo la 001: descrizione (003), fatturato_da_sergio (009)
-- ============================================================
CREATE TABLE IF NOT EXISTS public.fatture_soci (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  data                DATE NOT NULL,
  numero_fattura      TEXT,
  socio               TEXT NOT NULL CHECK (socio IN ('riccardo', 'mattia', 'sergio')),
  fatturato_da_sergio BOOLEAN DEFAULT false,
  imponibile          NUMERIC(12,2) NOT NULL,
  iva_pct             NUMERIC(5,2) DEFAULT 0,
  iva_importo         NUMERIC(12,2) GENERATED ALWAYS AS (imponibile * iva_pct / 100) STORED,
  totale_fattura      NUMERIC(12,2) GENERATED ALWAYS AS (imponibile * (1 + iva_pct / 100)) STORED,
  descrizione         TEXT,
  note                TEXT,
  created_at          TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 8. VERSAMENTI IVA (trimestrali)  — 004
-- Usata da: useFiscale, Fiscale, useDashboard
-- ============================================================
CREATE TABLE IF NOT EXISTS public.versamenti_iva (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  anno            INT NOT NULL,
  trimestre       INT NOT NULL CHECK (trimestre IN (1, 2, 3, 4)),
  importo         NUMERIC(12,2) NOT NULL CHECK (importo > 0),
  data_versamento DATE NOT NULL,
  note            TEXT,
  created_at      TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 9. VERSAMENTI RITENUTE (mensili)  — 004
-- Usata da: useFiscale, Fiscale, useDashboard
-- ============================================================
CREATE TABLE IF NOT EXISTS public.versamenti_ritenute (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  anno            INT NOT NULL,
  mese            INT NOT NULL CHECK (mese BETWEEN 1 AND 12),
  importo         NUMERIC(12,2) NOT NULL CHECK (importo > 0),
  data_versamento DATE NOT NULL,
  note            TEXT,
  created_at      TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 10. CATEGORIE SPESE personalizzate  — 005
-- (le categorie di default restano in src/utils/format.js)
-- Usata da: useImpostazioni, useCategorieSpese
-- ============================================================
CREATE TABLE IF NOT EXISTS public.categorie_spese (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  gruppo     TEXT NOT NULL,
  voce       TEXT NOT NULL,
  ordine     INT DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT now(),
  UNIQUE (gruppo, voce)
);

-- ============================================================
-- 11. BANCHE  — 005
-- Usata da: useImpostazioni, useBanche (SpeseForm)
-- ============================================================
CREATE TABLE IF NOT EXISTS public.banche (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nome       TEXT NOT NULL UNIQUE,
  ordine     INT DEFAULT 0,
  created_at TIMESTAMPTZ DEFAULT now()
);

-- ============================================================
-- 12. ALIQUOTE IVA  — 005
-- Usata da: useImpostazioni, useAliquoteIva
-- ============================================================
CREATE TABLE IF NOT EXISTS public.aliquote_iva (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  percentuale NUMERIC(5,2) NOT NULL UNIQUE,
  descrizione TEXT,
  predefinita BOOLEAN DEFAULT false,
  created_at  TIMESTAMPTZ DEFAULT now()
);

INSERT INTO public.aliquote_iva (percentuale, descrizione, predefinita) VALUES
  (0,  'Esente / Escluso IVA', false),
  (4,  'IVA agevolata 4%',     false),
  (10, 'IVA ridotta 10%',      false),
  (22, 'IVA ordinaria 22%',    true)
ON CONFLICT (percentuale) DO NOTHING;

-- ============================================================
-- INDICI
-- ============================================================
CREATE INDEX IF NOT EXISTS idx_fatture_entrata_data                  ON public.fatture_entrata(data);
CREATE INDEX IF NOT EXISTS idx_fatture_entrata_quote_soci_fattura    ON public.fatture_entrata_quote_soci(fattura_id);
CREATE INDEX IF NOT EXISTS idx_fatture_entrata_quote_soci_socio      ON public.fatture_entrata_quote_soci(socio);
CREATE INDEX IF NOT EXISTS idx_fatture_entrata_quote_agenti_fattura  ON public.fatture_entrata_quote_agenti(fattura_id);
CREATE INDEX IF NOT EXISTS idx_fatture_entrata_quote_agenti_agente   ON public.fatture_entrata_quote_agenti(agente_id);
CREATE INDEX IF NOT EXISTS idx_spese_data                            ON public.spese(data_documento);
CREATE INDEX IF NOT EXISTS idx_spese_mese_anno                       ON public.spese(mese, anno);
CREATE INDEX IF NOT EXISTS idx_spese_quote_soci_spesa                ON public.spese_quote_soci(spesa_id);
CREATE INDEX IF NOT EXISTS idx_spese_quote_soci_socio                ON public.spese_quote_soci(socio);
CREATE INDEX IF NOT EXISTS idx_fatture_soci_socio                    ON public.fatture_soci(socio);
CREATE INDEX IF NOT EXISTS idx_fatture_soci_data                     ON public.fatture_soci(data);
CREATE INDEX IF NOT EXISTS idx_versamenti_iva_anno_trim              ON public.versamenti_iva(anno, trimestre);
CREATE INDEX IF NOT EXISTS idx_versamenti_ritenute_anno_mese         ON public.versamenti_ritenute(anno, mese);

-- ============================================================
-- SICUREZZA: GRANT, RLS e POLICY
-- Solo `authenticated` può leggere/scrivere. `anon` non ha alcun
-- privilegio sulle tabelle (Supabase di default concede tutto ad anon
-- sulle nuove tabelle in public: qui lo revochiamo esplicitamente).
-- ============================================================
GRANT USAGE ON SCHEMA public TO authenticated;

DO $$
DECLARE
  t TEXT;
  tabelle TEXT[] := ARRAY[
    'agenti',
    'fatture_entrata',
    'fatture_entrata_quote_soci',
    'fatture_entrata_quote_agenti',
    'spese',
    'spese_quote_soci',
    'fatture_soci',
    'versamenti_iva',
    'versamenti_ritenute',
    'categorie_spese',
    'banche',
    'aliquote_iva'
  ];
BEGIN
  FOREACH t IN ARRAY tabelle LOOP
    -- Privilegi
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, public', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t);

    -- RLS
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);

    -- Policy (rimuove anche la vecchia "auth_full_access" se presente)
    EXECUTE format('DROP POLICY IF EXISTS "auth_full_access" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "authenticated_select" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "authenticated_insert" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "authenticated_update" ON public.%I', t);
    EXECUTE format('DROP POLICY IF EXISTS "authenticated_delete" ON public.%I', t);

    EXECUTE format('CREATE POLICY "authenticated_select" ON public.%I FOR SELECT TO authenticated USING (true)', t);
    EXECUTE format('CREATE POLICY "authenticated_insert" ON public.%I FOR INSERT TO authenticated WITH CHECK (true)', t);
    EXECUTE format('CREATE POLICY "authenticated_update" ON public.%I FOR UPDATE TO authenticated USING (true) WITH CHECK (true)', t);
    EXECUTE format('CREATE POLICY "authenticated_delete" ON public.%I FOR DELETE TO authenticated USING (true)', t);
  END LOOP;
END
$$;

-- La funzione del trigger non deve essere invocabile direttamente via API
REVOKE ALL ON FUNCTION public.trg_spese_escludi_da_residuo() FROM anon, public;

-- Evita che tabelle create in futuro in public ricevano privilegi per anon
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES    FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon;
