-- ---------------------------------------------------------------------------
-- Cấu hình máy bay và sơ đồ ghế (theo hãng + loại máy bay)
-- ---------------------------------------------------------------------------
CREATE TABLE aircraft_configurations (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    airline_id     UUID         NOT NULL REFERENCES airlines(id),
    aircraft_type  VARCHAR(16)  NOT NULL,
    name           VARCHAR(64)  NOT NULL,
    total_seats    INT          NOT NULL DEFAULT 0 CHECK (total_seats >= 0),
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_aircraft_configurations UNIQUE (airline_id, aircraft_type)
);

CREATE TABLE seats (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    configuration_id  UUID          NOT NULL REFERENCES aircraft_configurations(id),
    seat_number       VARCHAR(4)    NOT NULL CHECK (seat_number ~ '^[1-9][0-9]?[A-K]$'),
    row_no            SMALLINT      NOT NULL CHECK (row_no > 0),
    column_letter     CHAR(1)       NOT NULL CHECK (column_letter ~ '^[A-K]$'),
    cabin_class       VARCHAR(16)   NOT NULL
        CHECK (cabin_class IN ('ECONOMY', 'PREMIUM_ECONOMY', 'BUSINESS', 'FIRST')),
    seat_type         VARCHAR(8)    NOT NULL CHECK (seat_type IN ('WINDOW', 'MIDDLE', 'AISLE')),
    exit_row          BOOLEAN       NOT NULL DEFAULT FALSE,
    extra_legroom     BOOLEAN       NOT NULL DEFAULT FALSE,
    selection_fee     NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (selection_fee >= 0),
    blocked           BOOLEAN       NOT NULL DEFAULT FALSE,

    CONSTRAINT uq_seats_configuration_number UNIQUE (configuration_id, seat_number)
);

INSERT INTO aircraft_configurations (airline_id, aircraft_type, name)
SELECT a.id, v.aircraft_type, v.name
FROM (VALUES
    ('VNA', 'A321',     'Vietnam Airlines A321'),
    ('VNA', 'A350-900', 'Vietnam Airlines A350-900'),
    ('VJ',  'A321',     'Vietjet A321'),
    ('SPA', 'A321',     'Sun PhuQuoc Airways A321')
) AS v (airline_code, aircraft_type, name)
JOIN airlines a ON a.code = v.airline_code;

-- Sinh ghế: mỗi khoang gồm số hàng và bố cục cột; hàng đánh số liên tục từ đầu máy bay.
-- Hàng đầu khoang phổ thông và hàng thoát hiểm có chỗ để chân rộng, thu phí chọn ghế.
WITH cabins (airline_code, aircraft_type, seq, cabin_class, row_count, layout, exit_row_offset) AS (
    VALUES
        ('VNA', 'A321',     1, 'BUSINESS',        5,  'ACDF',      NULL),
        ('VNA', 'A321',     2, 'PREMIUM_ECONOMY', 3,  'ABCDEF',    NULL),
        ('VNA', 'A321',     3, 'ECONOMY',         25, 'ABCDEF',    10),
        ('VNA', 'A350-900', 1, 'BUSINESS',        8,  'ADGK',      NULL),
        ('VNA', 'A350-900', 2, 'PREMIUM_ECONOMY', 4,  'ACDEFGHK',  NULL),
        ('VNA', 'A350-900', 3, 'ECONOMY',         27, 'ABCDEFGHK', 12),
        ('VJ',  'A321',     1, 'BUSINESS',        5,  'ACDF',      NULL),
        ('VJ',  'A321',     2, 'PREMIUM_ECONOMY', 5,  'ABCDEF',    NULL),
        ('VJ',  'A321',     3, 'ECONOMY',         31, 'ABCDEF',    10),
        ('SPA', 'A321',     1, 'BUSINESS',        5,  'ACDF',      NULL),
        ('SPA', 'A321',     2, 'ECONOMY',         31, 'ABCDEF',    10)
),
numbered AS (
    SELECT c.*,
           coalesce(sum(row_count) OVER (PARTITION BY airline_code, aircraft_type ORDER BY seq
                                         ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS row_offset
    FROM cabins c
),
layouts (layout, letter, seat_type) AS (
    VALUES
        ('ACDF', 'A', 'WINDOW'), ('ACDF', 'C', 'AISLE'), ('ACDF', 'D', 'AISLE'), ('ACDF', 'F', 'WINDOW'),
        ('ADGK', 'A', 'WINDOW'), ('ADGK', 'D', 'AISLE'), ('ADGK', 'G', 'AISLE'), ('ADGK', 'K', 'WINDOW'),
        ('ABCDEF', 'A', 'WINDOW'), ('ABCDEF', 'B', 'MIDDLE'), ('ABCDEF', 'C', 'AISLE'),
        ('ABCDEF', 'D', 'AISLE'),  ('ABCDEF', 'E', 'MIDDLE'), ('ABCDEF', 'F', 'WINDOW'),
        ('ACDEFGHK', 'A', 'WINDOW'), ('ACDEFGHK', 'C', 'AISLE'), ('ACDEFGHK', 'D', 'AISLE'),
        ('ACDEFGHK', 'E', 'MIDDLE'), ('ACDEFGHK', 'F', 'MIDDLE'), ('ACDEFGHK', 'G', 'AISLE'),
        ('ACDEFGHK', 'H', 'AISLE'),  ('ACDEFGHK', 'K', 'WINDOW'),
        ('ABCDEFGHK', 'A', 'WINDOW'), ('ABCDEFGHK', 'B', 'MIDDLE'), ('ABCDEFGHK', 'C', 'AISLE'),
        ('ABCDEFGHK', 'D', 'AISLE'),  ('ABCDEFGHK', 'E', 'MIDDLE'), ('ABCDEFGHK', 'F', 'AISLE'),
        ('ABCDEFGHK', 'G', 'AISLE'),  ('ABCDEFGHK', 'H', 'MIDDLE'), ('ABCDEFGHK', 'K', 'WINDOW')
)
INSERT INTO seats (configuration_id, seat_number, row_no, column_letter, cabin_class, seat_type,
                   exit_row, extra_legroom, selection_fee)
SELECT ac.id,
       (n.row_offset + g.r)::text || l.letter,
       n.row_offset + g.r,
       l.letter,
       n.cabin_class,
       l.seat_type,
       coalesce(g.r = 1 + n.exit_row_offset, FALSE),
       n.cabin_class = 'ECONOMY' AND (g.r = 1 OR g.r = 1 + n.exit_row_offset),
       CASE WHEN n.cabin_class = 'ECONOMY' AND (g.r = 1 OR g.r = 1 + n.exit_row_offset) THEN 150000 ELSE 0 END
FROM numbered n
JOIN airlines a                  ON a.code = n.airline_code
JOIN aircraft_configurations ac  ON ac.airline_id = a.id AND ac.aircraft_type = n.aircraft_type
CROSS JOIN LATERAL generate_series(1, n.row_count) AS g (r)
JOIN layouts l                   ON l.layout = n.layout;

UPDATE aircraft_configurations ac
SET total_seats = (SELECT count(*) FROM seats s WHERE s.configuration_id = ac.id);

-- ---------------------------------------------------------------------------
-- Chuyến bay: gắn cấu hình máy bay, trạng thái khai thác, giờ thực tế
-- ---------------------------------------------------------------------------
ALTER TABLE flights
    ALTER COLUMN aircraft_type SET NOT NULL,
    ADD CONSTRAINT fk_flights_aircraft_configuration FOREIGN KEY (airline_id, aircraft_type)
        REFERENCES aircraft_configurations (airline_id, aircraft_type),
    ADD COLUMN status VARCHAR(16) NOT NULL DEFAULT 'SCHEDULED' CHECK (status IN
        ('SCHEDULED', 'DELAYED', 'BOARDING', 'DEPARTED', 'ARRIVED', 'CANCELLED', 'DIVERTED')),
    ADD COLUMN departure_gate         VARCHAR(8)  NULL,
    ADD COLUMN estimated_departure_at TIMESTAMPTZ NULL,
    ADD COLUMN actual_departure_at    TIMESTAMPTZ NULL,
    ADD COLUMN actual_arrival_at      TIMESTAMPTZ NULL;

-- ---------------------------------------------------------------------------
-- Phí chọn ghế trong giá chặng
-- ---------------------------------------------------------------------------
ALTER TABLE booking_items DROP COLUMN total_amount;
ALTER TABLE booking_items
    ADD COLUMN seat_fee NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (seat_fee >= 0);
ALTER TABLE booking_items
    ADD COLUMN total_amount NUMERIC(12,2) GENERATED ALWAYS AS
        (base_fare + vat_amount + airport_fee + security_fee + service_fee + baggage_price + seat_fee) STORED;

-- ---------------------------------------------------------------------------
-- Check-in, thẻ lên máy bay, thẻ hành lý
-- ---------------------------------------------------------------------------
ALTER TABLE airlines
    ADD COLUMN online_checkin_opens_hours  INT NOT NULL DEFAULT 24 CHECK (online_checkin_opens_hours > 0),
    ADD COLUMN checkin_closes_minutes      INT NOT NULL DEFAULT 40 CHECK (checkin_closes_minutes > 0),
    ADD COLUMN boarding_closes_minutes     INT NOT NULL DEFAULT 15 CHECK (boarding_closes_minutes > 0);

ALTER TABLE booking_items ADD CONSTRAINT uq_booking_items_id_flight UNIQUE (id, flight_id);

CREATE TABLE boarding_passes (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_item_id  UUID         NOT NULL UNIQUE,
    flight_id        UUID         NOT NULL,
    checkin_channel  VARCHAR(8)   NOT NULL CHECK (checkin_channel IN ('ONLINE', 'KIOSK', 'COUNTER')),
    sequence_no      INT          NOT NULL CHECK (sequence_no > 0),
    boarding_group   VARCHAR(4)   NULL,
    gate             VARCHAR(8)   NULL,
    boarding_at      TIMESTAMPTZ  NULL,
    barcode          TEXT         NOT NULL,
    checked_in_at    TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    boarded_at       TIMESTAMPTZ  NULL,
    cancelled_at     TIMESTAMPTZ  NULL,

    CONSTRAINT fk_boarding_passes_item FOREIGN KEY (booking_item_id, flight_id)
        REFERENCES booking_items (id, flight_id),
    CONSTRAINT uq_boarding_passes_sequence UNIQUE (flight_id, sequence_no)
);

CREATE TABLE baggage_tags (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_item_id  UUID          NOT NULL REFERENCES booking_items(id),
    tag_number       VARCHAR(10)   NOT NULL UNIQUE CHECK (tag_number ~ '^[0-9]{10}$'),
    weight_kg        NUMERIC(5,1)  NOT NULL CHECK (weight_kg > 0),
    status           VARCHAR(16)   NOT NULL DEFAULT 'CHECKED'
        CHECK (status IN ('CHECKED', 'LOADED', 'ARRIVED', 'DELAYED', 'LOST')),
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_baggage_tags_item ON baggage_tags (booking_item_id);
