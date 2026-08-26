-- Ritenuta d'acconto (importo fisso, non incide su imponibile/IVA/residui soci),
-- nota di credito collegata (tracciata ma esclusa da tutti i calcoli) e data pagamento.
ALTER TABLE fatture_entrata ADD COLUMN IF NOT EXISTS ritenuta_acconto NUMERIC(12,2) DEFAULT 0;
ALTER TABLE fatture_entrata ADD COLUMN IF NOT EXISTS ndc_numero TEXT;
ALTER TABLE fatture_entrata ADD COLUMN IF NOT EXISTS ndc_importo NUMERIC(12,2) DEFAULT 0;
ALTER TABLE fatture_entrata ADD COLUMN IF NOT EXISTS data_pagamento DATE;
