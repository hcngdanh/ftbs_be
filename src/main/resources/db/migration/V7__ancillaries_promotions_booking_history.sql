-- ---------------------------------------------------------------------------
-- Dịch vụ bổ trợ: suất ăn, hỗ trợ đặc biệt, dụng cụ thể thao, ưu tiên, bảo hiểm...
-- ---------------------------------------------------------------------------
CREATE TABLE ancillary_products (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    airline_id         UUID          NOT NULL REFERENCES airlines(id),
    code               VARCHAR(32)   NOT NULL,
    category           VARCHAR(24)   NOT NULL CHECK (category IN
        ('MEAL', 'SPECIAL_ASSISTANCE', 'SPORTS_EQUIPMENT', 'PRIORITY', 'INSURANCE', 'LOUNGE', 'PET')),
    name               VARCHAR(128)  NOT NULL,
    description        TEXT          NULL,
    ssr_code           CHAR(4)       NULL CHECK (ssr_code ~ '^[A-Z]{4}$'),
    price              NUMERIC(12,2) NOT NULL CHECK (price >= 0),
    max_per_passenger  INT           NOT NULL DEFAULT 1 CHECK (max_per_passenger > 0),
    active             BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_ancillary_products_airline_code UNIQUE (airline_id, code)
);

CREATE TABLE booking_item_ancillaries (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_item_id       UUID          NOT NULL REFERENCES booking_items(id),
    ancillary_product_id  UUID          NOT NULL REFERENCES ancillary_products(id),
    quantity              INT           NOT NULL DEFAULT 1 CHECK (quantity > 0),
    unit_price            NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    total_price           NUMERIC(12,2) GENERATED ALWAYS AS (unit_price * quantity) STORED,
    status                VARCHAR(16)   NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'CANCELLED', 'REFUNDED')),
    note                  VARCHAR(255)  NULL,
    created_at            TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at            TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_item_ancillary UNIQUE (booking_item_id, ancillary_product_id)
);

INSERT INTO ancillary_products (airline_id, code, category, name, ssr_code, price, max_per_passenger)
SELECT a.id, v.code, v.category, v.name, v.ssr_code, v.price, v.max_qty
FROM (VALUES
    ('VNA', 'MEAL_VGML',      'MEAL',               'Suất ăn chay',                    'VGML', 0,       1),
    ('VNA', 'MEAL_CHML',      'MEAL',               'Suất ăn trẻ em',                  'CHML', 0,       1),
    ('VNA', 'WCHR',           'SPECIAL_ASSISTANCE', 'Xe lăn (đi lại được cầu thang)',  'WCHR', 0,       1),
    ('VNA', 'GOLF',           'SPORTS_EQUIPMENT',   'Bộ dụng cụ golf',                 'SPEQ', 400000,  1),
    ('VNA', 'LOUNGE',         'LOUNGE',             'Phòng chờ thương gia',            NULL,   600000,  1),
    ('VJ',  'MEAL_COMBO',     'MEAL',               'Combo cơm và nước',               NULL,   90000,   3),
    ('VJ',  'WCHR',           'SPECIAL_ASSISTANCE', 'Xe lăn (đi lại được cầu thang)',  'WCHR', 0,       1),
    ('VJ',  'GOLF',           'SPORTS_EQUIPMENT',   'Bộ dụng cụ golf',                 'SPEQ', 350000,  1),
    ('VJ',  'PRIORITY',       'PRIORITY',           'Làm thủ tục và lên máy bay ưu tiên', NULL, 120000,  1),
    ('VJ',  'INSURANCE',      'INSURANCE',          'Bảo hiểm du lịch',                NULL,   60000,   1),
    ('SPA', 'MEAL_SET',       'MEAL',               'Suất ăn nóng',                    NULL,   120000,  2),
    ('SPA', 'WCHR',           'SPECIAL_ASSISTANCE', 'Xe lăn (đi lại được cầu thang)',  'WCHR', 0,       1),
    ('SPA', 'DIVING',         'SPORTS_EQUIPMENT',   'Dụng cụ lặn',                     'SPEQ', 300000,  1)
) AS v (airline_code, code, category, name, ssr_code, price, max_qty)
JOIN airlines a ON a.code = v.airline_code;

-- ---------------------------------------------------------------------------
-- Mã khuyến mãi
-- ---------------------------------------------------------------------------
CREATE TABLE promo_codes (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code              VARCHAR(32)   NOT NULL UNIQUE CHECK (code = upper(code)),
    description       VARCHAR(255)  NULL,
    discount_type     VARCHAR(8)    NOT NULL CHECK (discount_type IN ('PERCENT', 'FIXED')),
    discount_value    NUMERIC(12,2) NOT NULL CHECK (discount_value > 0),
    max_discount      NUMERIC(12,2) NULL CHECK (max_discount > 0),
    min_order_amount  NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (min_order_amount >= 0),
    airline_id        UUID          NULL REFERENCES airlines(id),
    valid_from        TIMESTAMPTZ   NOT NULL,
    valid_to          TIMESTAMPTZ   NOT NULL,
    usage_limit       INT           NULL CHECK (usage_limit > 0),
    used_count        INT           NOT NULL DEFAULT 0 CHECK (used_count >= 0),
    per_user_limit    INT           NULL CHECK (per_user_limit > 0),
    active            BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT ck_promo_codes_period  CHECK (valid_to > valid_from),
    CONSTRAINT ck_promo_codes_percent CHECK (discount_type <> 'PERCENT' OR discount_value <= 100),
    -- Tăng used_count bằng một câu UPDATE: hết lượt thì câu UPDATE lỗi, không bán vượt
    CONSTRAINT ck_promo_codes_usage   CHECK (usage_limit IS NULL OR used_count <= usage_limit)
);

CREATE TABLE promo_redemptions (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    promo_code_id    UUID          NOT NULL REFERENCES promo_codes(id),
    booking_id       UUID          NOT NULL UNIQUE REFERENCES bookings(id),
    user_id          UUID          NULL REFERENCES users(id),
    discount_amount  NUMERIC(12,2) NOT NULL CHECK (discount_amount > 0),
    status           VARCHAR(16)   NOT NULL DEFAULT 'APPLIED' CHECK (status IN ('APPLIED', 'RELEASED')),
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_promo_redemptions_code_user ON promo_redemptions (promo_code_id, user_id);

ALTER TABLE bookings
    ADD COLUMN discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0);

INSERT INTO promo_codes (code, description, discount_type, discount_value, max_discount, min_order_amount,
                         airline_id, valid_from, valid_to, usage_limit, per_user_limit)
VALUES
    ('WELCOME10', 'Giảm 10% cho đơn đầu tiên, tối đa 200.000đ', 'PERCENT', 10, 200000, 1000000,
     NULL, now(), now() + INTERVAL '90 days', NULL, 1),
    ('TET2027', 'Giảm 150.000đ dịp Tết', 'FIXED', 150000, NULL, 1500000,
     NULL, now(), now() + INTERVAL '45 days', 1000, 2),
    ('VJFLASH', 'Flash sale Vietjet: giảm 30%, chỉ 5 lượt', 'PERCENT', 30, 500000, 0,
     (SELECT id FROM airlines WHERE code = 'VJ'), now(), now() + INTERVAL '7 days', 5, 1);

-- ---------------------------------------------------------------------------
-- Lịch sử trạng thái booking
-- ---------------------------------------------------------------------------
CREATE TABLE booking_status_history (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id   UUID         NOT NULL REFERENCES bookings(id),
    from_status  VARCHAR(16)  NULL,
    to_status    VARCHAR(16)  NOT NULL,
    reason       VARCHAR(255) NULL,
    actor_type   VARCHAR(16)  NOT NULL CHECK (actor_type IN ('SYSTEM', 'CUSTOMER', 'STAFF', 'PAYMENT_PROVIDER')),
    actor_id     UUID         NULL REFERENCES users(id),
    request_id   VARCHAR(64)  NULL,
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_booking_status_history_booking ON booking_status_history (booking_id, created_at);
