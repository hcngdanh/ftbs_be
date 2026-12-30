CREATE TABLE airlines (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code        VARCHAR(8)   NOT NULL UNIQUE,
    name        VARCHAR(128) NOT NULL,
    created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- Hạng vé theo chính sách từng hãng (vd. VJ: Eco, Deluxe, SkyBoss).
-- Giá vé = flights.base_price * price_multiplier.
CREATE TABLE fare_classes (
    id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    airline_id             UUID          NOT NULL REFERENCES airlines(id),
    code                   VARCHAR(32)   NOT NULL,
    name                   VARCHAR(64)   NOT NULL,
    cabin_class            VARCHAR(16)   NOT NULL
        CHECK (cabin_class IN ('ECONOMY', 'PREMIUM_ECONOMY', 'BUSINESS', 'FIRST')),
    price_multiplier       NUMERIC(5,2)  NOT NULL CHECK (price_multiplier > 0),
    carry_on_kg            INT           NOT NULL CHECK (carry_on_kg >= 0),
    checked_baggage_kg     INT           NOT NULL DEFAULT 0 CHECK (checked_baggage_kg >= 0),
    refundable             BOOLEAN       NOT NULL DEFAULT FALSE,
    change_fee             NUMERIC(12,2) NULL CHECK (change_fee >= 0), -- NULL = không cho đổi
    active                 BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at             TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at             TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_fare_class_airline_code UNIQUE (airline_id, code)
);

-- Gói hành lý ký gửi mua thêm của từng hãng
CREATE TABLE baggage_options (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    airline_id  UUID          NOT NULL REFERENCES airlines(id),
    weight_kg   INT           NOT NULL CHECK (weight_kg > 0),
    price       NUMERIC(12,2) NOT NULL CHECK (price >= 0),
    active      BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_baggage_option_airline_weight UNIQUE (airline_id, weight_kg)
);

-- flights.airline_id: điền từ tiền tố của flight_code rồi mới đặt NOT NULL
ALTER TABLE flights ADD COLUMN airline_id UUID REFERENCES airlines(id);

-- Để booking_items tham chiếu (booking_id, flight_id), đảm bảo ghế cùng chuyến với booking
ALTER TABLE bookings ADD CONSTRAINT uq_bookings_id_flight UNIQUE (id, flight_id);

-- Mỗi ghế trong một booking. Hành lý được phép (carry_on_kg, included_checked_kg) và giá
-- được chụp lại lúc đặt, để hãng đổi chính sách sau đó không ảnh hưởng vé đã bán.
CREATE TABLE booking_items (
    id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id           UUID          NOT NULL,
    flight_id            UUID          NOT NULL,
    fare_class_id        UUID          NOT NULL REFERENCES fare_classes(id),
    seat_number          VARCHAR(4)    NULL CHECK (seat_number ~ '^[1-9][0-9]?[A-K]$'),
    carry_on_kg          INT           NOT NULL CHECK (carry_on_kg >= 0),
    included_checked_kg  INT           NOT NULL CHECK (included_checked_kg >= 0),
    baggage_option_id    UUID          NULL REFERENCES baggage_options(id),
    extra_checked_kg     INT           NOT NULL DEFAULT 0 CHECK (extra_checked_kg >= 0),
    fare_price           NUMERIC(12,2) NOT NULL CHECK (fare_price >= 0),
    baggage_price        NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (baggage_price >= 0),
    released_at          TIMESTAMPTZ   NULL, -- set khi booking EXPIRED/CANCELLED để trả ghế
    created_at           TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at           TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_booking_items_booking FOREIGN KEY (booking_id, flight_id)
        REFERENCES bookings (id, flight_id),
    CONSTRAINT ck_booking_items_baggage CHECK (
        (baggage_option_id IS NULL AND extra_checked_kg = 0 AND baggage_price = 0)
        OR (baggage_option_id IS NOT NULL AND extra_checked_kg > 0))
);

CREATE INDEX idx_booking_items_booking ON booking_items (booking_id);

-- Một ghế chỉ thuộc một booking còn hiệu lực; hai request chọn cùng ghế thì một request bị lỗi unique
CREATE UNIQUE INDEX uq_booking_items_active_seat
    ON booking_items (flight_id, seat_number)
    WHERE seat_number IS NOT NULL AND released_at IS NULL;

-- ---------------------------------------------------------------------------
-- Dữ liệu mẫu (số liệu minh hoạ, không phải chính sách chính thức của hãng)
-- ---------------------------------------------------------------------------
INSERT INTO airlines (code, name) VALUES
    ('VNA', 'Vietnam Airlines'),
    ('VJ',  'Vietjet Air'),
    ('SPA', 'Sun PhuQuoc Airways');

INSERT INTO fare_classes (airline_id, code, name, cabin_class, price_multiplier,
                          carry_on_kg, checked_baggage_kg, refundable, change_fee)
SELECT a.id, v.code, v.name, v.cabin_class, v.price_multiplier,
       v.carry_on_kg, v.checked_baggage_kg, v.refundable, v.change_fee
FROM (VALUES
    ('VNA', 'ECONOMY_LITE',     'Phổ thông Tiết kiệm', 'ECONOMY',         0.85, 12, 0,  FALSE, NULL),
    ('VNA', 'ECONOMY',          'Phổ thông',           'ECONOMY',         1.00, 12, 23, FALSE, 350000),
    ('VNA', 'PREMIUM_ECONOMY',  'Phổ thông Đặc biệt',  'PREMIUM_ECONOMY', 1.60, 12, 32, TRUE,  200000),
    ('VNA', 'BUSINESS',         'Thương gia',          'BUSINESS',        2.80, 18, 64, TRUE,  0),

    ('VJ',  'ECO',              'Eco',                 'ECONOMY',         1.00, 7,  0,  FALSE, NULL),
    ('VJ',  'DELUXE',           'Deluxe',              'ECONOMY',         1.35, 7,  20, FALSE, 300000),
    ('VJ',  'SKYBOSS',          'SkyBoss',             'PREMIUM_ECONOMY', 2.10, 10, 30, TRUE,  0),
    ('VJ',  'BUSINESS',         'SkyBoss Business',    'BUSINESS',        2.70, 18, 40, TRUE,  0),

    ('SPA', 'ECONOMY_SAVER',    'Phổ thông Tiết kiệm', 'ECONOMY',         1.00, 7,  0,  FALSE, NULL),
    ('SPA', 'ECONOMY_FLEX',     'Phổ thông Linh hoạt', 'ECONOMY',         1.30, 7,  20, FALSE, 250000),
    ('SPA', 'BUSINESS',         'Thương gia',          'BUSINESS',        2.50, 14, 30, TRUE,  0)
) AS v (airline_code, code, name, cabin_class, price_multiplier,
        carry_on_kg, checked_baggage_kg, refundable, change_fee)
JOIN airlines a ON a.code = v.airline_code;

INSERT INTO baggage_options (airline_id, weight_kg, price)
SELECT a.id, v.weight_kg, v.price
FROM (VALUES
    ('VNA', 23, 450000), ('VNA', 32, 650000),
    ('VJ',  15, 200000), ('VJ',  20, 250000), ('VJ', 25, 320000), ('VJ', 30, 380000), ('VJ', 40, 550000),
    ('SPA', 20, 240000), ('SPA', 30, 360000)
) AS v (airline_code, weight_kg, price)
JOIN airlines a ON a.code = v.airline_code;

UPDATE flights f
SET airline_id = a.id
FROM airlines a
WHERE a.code = regexp_replace(f.flight_code, '[0-9]+$', '');

ALTER TABLE flights ALTER COLUMN airline_id SET NOT NULL;

CREATE INDEX idx_flights_airline ON flights (airline_id);
