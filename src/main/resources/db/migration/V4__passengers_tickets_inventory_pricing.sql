-- ---------------------------------------------------------------------------
-- Sân bay
-- ---------------------------------------------------------------------------
CREATE TABLE airports (
    code                   CHAR(3)       PRIMARY KEY,
    name                   VARCHAR(128)  NOT NULL,
    city                   VARCHAR(64)   NOT NULL,
    country_code           CHAR(2)       NOT NULL,
    timezone               VARCHAR(64)   NOT NULL,
    passenger_service_fee  NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (passenger_service_fee >= 0),
    security_fee           NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (security_fee >= 0)
);

INSERT INTO airports (code, name, city, country_code, timezone, passenger_service_fee, security_fee) VALUES
    ('SGN', 'Tân Sơn Nhất',  'TP. Hồ Chí Minh', 'VN', 'Asia/Ho_Chi_Minh', 100000, 20000),
    ('HAN', 'Nội Bài',       'Hà Nội',          'VN', 'Asia/Ho_Chi_Minh', 100000, 20000),
    ('DAD', 'Đà Nẵng',       'Đà Nẵng',         'VN', 'Asia/Ho_Chi_Minh', 100000, 20000),
    ('PQC', 'Phú Quốc',      'Phú Quốc',        'VN', 'Asia/Ho_Chi_Minh', 90000,  20000),
    ('CXR', 'Cam Ranh',      'Nha Trang',       'VN', 'Asia/Ho_Chi_Minh', 90000,  20000),
    ('DLI', 'Liên Khương',   'Đà Lạt',          'VN', 'Asia/Ho_Chi_Minh', 80000,  20000),
    ('HPH', 'Cát Bi',        'Hải Phòng',       'VN', 'Asia/Ho_Chi_Minh', 80000,  20000),
    ('VCA', 'Cần Thơ',       'Cần Thơ',         'VN', 'Asia/Ho_Chi_Minh', 80000,  20000),
    ('HUI', 'Phú Bài',       'Huế',             'VN', 'Asia/Ho_Chi_Minh', 80000,  20000),
    ('VII', 'Vinh',          'Vinh',            'VN', 'Asia/Ho_Chi_Minh', 80000,  20000);

-- ---------------------------------------------------------------------------
-- Chuyến bay: sân bay, giờ đến, nhà ga, loại máy bay
-- ---------------------------------------------------------------------------
ALTER TABLE flights
    ADD CONSTRAINT fk_flights_origin      FOREIGN KEY (origin)      REFERENCES airports(code),
    ADD CONSTRAINT fk_flights_destination FOREIGN KEY (destination) REFERENCES airports(code),
    ADD CONSTRAINT ck_flights_route       CHECK (origin <> destination),
    ADD COLUMN arrival_at         TIMESTAMPTZ,
    ADD COLUMN departure_terminal VARCHAR(8),
    ADD COLUMN arrival_terminal   VARCHAR(8),
    ADD COLUMN aircraft_type      VARCHAR(16);

UPDATE flights f
SET arrival_at    = f.departure_at + make_interval(mins => r.minutes),
    aircraft_type = CASE WHEN f.total_seats >= 300 THEN 'A350-900' ELSE 'A321' END,
    departure_terminal = CASE WHEN f.origin IN ('SGN', 'HAN') THEN 'T1' END,
    arrival_terminal   = CASE WHEN f.destination IN ('SGN', 'HAN') THEN 'T1' END
FROM (VALUES
    ('HAN', 'SGN', 130), ('DAD', 'SGN', 80), ('DAD', 'HAN', 80), ('PQC', 'SGN', 60),
    ('HAN', 'PQC', 135), ('CXR', 'HAN', 110), ('DAD', 'PQC', 95)
) AS r (a, b, minutes)
WHERE least(f.origin, f.destination) = r.a AND greatest(f.origin, f.destination) = r.b;

ALTER TABLE flights
    ALTER COLUMN arrival_at SET NOT NULL,
    ADD CONSTRAINT ck_flights_arrival CHECK (arrival_at > departure_at);

-- ---------------------------------------------------------------------------
-- Hãng bay và hạng vé: tiền tố số vé, điều kiện vé, hành lý theo kiện
-- ---------------------------------------------------------------------------
ALTER TABLE airlines ADD COLUMN ticket_prefix CHAR(3) CHECK (ticket_prefix ~ '^[0-9]{3}$');
UPDATE airlines SET ticket_prefix = CASE code WHEN 'VNA' THEN '738' WHEN 'VJ' THEN '978' WHEN 'SPA' THEN '991' END;
ALTER TABLE airlines ALTER COLUMN ticket_prefix SET NOT NULL;

ALTER TABLE fare_classes
    ADD COLUMN carry_on_pieces        INT NOT NULL DEFAULT 1 CHECK (carry_on_pieces >= 0),
    ADD COLUMN checked_baggage_pieces INT NOT NULL DEFAULT 0 CHECK (checked_baggage_pieces >= 0),
    ADD COLUMN refund_fee             NUMERIC(12,2) NULL CHECK (refund_fee >= 0),
    ADD COLUMN no_show_fee            NUMERIC(12,2) NULL CHECK (no_show_fee >= 0);

UPDATE fare_classes SET
    carry_on_pieces        = CASE WHEN cabin_class = 'BUSINESS' THEN 2 ELSE 1 END,
    checked_baggage_pieces = CASE WHEN checked_baggage_kg = 0 THEN 0
                                  WHEN code = 'BUSINESS' AND checked_baggage_kg >= 64 THEN 2
                                  ELSE 1 END,
    refund_fee             = CASE WHEN refundable THEN CASE WHEN cabin_class = 'BUSINESS' THEN 0 ELSE 300000 END END,
    no_show_fee            = CASE WHEN change_fee IS NOT NULL THEN 500000 END;

ALTER TABLE fare_classes ADD CONSTRAINT ck_fare_classes_refund CHECK (refundable = (refund_fee IS NOT NULL));

-- ---------------------------------------------------------------------------
-- Tồn kho ghế và giá theo từng hạng vé trên từng chuyến
-- (thay cho flights.base_price/total_seats/available_seats và fare_classes.price_multiplier)
-- ---------------------------------------------------------------------------
CREATE TABLE flight_fare_inventory (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    flight_id        UUID          NOT NULL REFERENCES flights(id),
    fare_class_id    UUID          NOT NULL REFERENCES fare_classes(id),
    booking_class    CHAR(1)       NOT NULL CHECK (booking_class ~ '^[A-Z]$'),
    base_fare        NUMERIC(12,2) NOT NULL CHECK (base_fare >= 0),
    total_seats      INT           NOT NULL CHECK (total_seats >= 0),
    available_seats  INT           NOT NULL CHECK (available_seats >= 0 AND available_seats <= total_seats),
    version          BIGINT        NOT NULL DEFAULT 0,
    created_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_inventory_flight_fare_class UNIQUE (flight_id, fare_class_id)
);

-- Chia ghế của mỗi chuyến theo tỉ lệ hạng vé. Các chuyến test race condition (id 00000000-...)
-- giữ nguyên số ghế còn lại ở hạng rẻ nhất, các hạng khác hết ghế.
WITH allocation (airline_code, fare_code, booking_class, share, cheapest) AS (
    VALUES
        ('VNA', 'ECONOMY_LITE',    'Q', 0.25, TRUE),
        ('VNA', 'ECONOMY',         'Y', 0.55, FALSE),
        ('VNA', 'PREMIUM_ECONOMY', 'W', 0.10, FALSE),
        ('VNA', 'BUSINESS',        'J', 0.10, FALSE),
        ('VJ',  'ECO',             'E', 0.50, TRUE),
        ('VJ',  'DELUXE',          'D', 0.30, FALSE),
        ('VJ',  'SKYBOSS',         'S', 0.12, FALSE),
        ('VJ',  'BUSINESS',        'J', 0.08, FALSE),
        ('SPA', 'ECONOMY_SAVER',   'Q', 0.50, TRUE),
        ('SPA', 'ECONOMY_FLEX',    'Y', 0.40, FALSE),
        ('SPA', 'BUSINESS',        'J', 0.10, FALSE)
),
src AS (
    SELECT f.id AS flight_id, fc.id AS fare_class_id, al.booking_class, al.cheapest,
           round(f.base_price * fc.price_multiplier, -3) AS base_fare,
           floor(f.total_seats * al.share)::int     AS share_total,
           floor(f.available_seats * al.share)::int AS share_available,
           f.available_seats,
           f.id::text LIKE '00000000-0000-0000-0000-%' AS race_test
    FROM flights f
    JOIN airlines a      ON a.id = f.airline_id
    JOIN allocation al   ON al.airline_code = a.code
    JOIN fare_classes fc ON fc.airline_id = a.id AND fc.code = al.fare_code
)
INSERT INTO flight_fare_inventory (flight_id, fare_class_id, booking_class, base_fare, total_seats, available_seats)
SELECT flight_id, fare_class_id, booking_class, base_fare,
       CASE WHEN race_test AND cheapest THEN greatest(share_total, available_seats) ELSE share_total END,
       CASE WHEN race_test THEN CASE WHEN cheapest THEN available_seats ELSE 0 END ELSE share_available END
FROM src;

CREATE INDEX idx_inventory_flight ON flight_fare_inventory (flight_id);

ALTER TABLE flights
    DROP COLUMN base_price,
    DROP COLUMN total_seats,
    DROP COLUMN available_seats,
    DROP COLUMN version;

ALTER TABLE fare_classes DROP COLUMN price_multiplier;

-- ---------------------------------------------------------------------------
-- Booking: mã đặt chỗ (PNR), liên hệ, tiền tệ; một booking có nhiều chặng
-- ---------------------------------------------------------------------------
ALTER TABLE bookings
    ADD COLUMN pnr           CHAR(6)      NOT NULL CHECK (pnr ~ '^[A-Z0-9]{6}$'),
    ADD COLUMN contact_email VARCHAR(255) NOT NULL,
    ADD COLUMN contact_phone VARCHAR(20)  NOT NULL,
    ADD COLUMN currency      CHAR(3)      NOT NULL DEFAULT 'VND',
    ADD CONSTRAINT uq_bookings_pnr UNIQUE (pnr);

ALTER TABLE booking_items DROP CONSTRAINT fk_booking_items_booking;
ALTER TABLE bookings DROP CONSTRAINT uq_bookings_id_flight;
ALTER TABLE bookings DROP COLUMN flight_id;

-- ---------------------------------------------------------------------------
-- Hành khách
-- ---------------------------------------------------------------------------
CREATE TABLE passengers (
    id                      UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id              UUID         NOT NULL REFERENCES bookings(id),
    passenger_type          CHAR(3)      NOT NULL CHECK (passenger_type IN ('ADT', 'CHD', 'INF')),
    title                   VARCHAR(4)   NOT NULL CHECK (title IN ('MR', 'MRS', 'MS', 'MSTR', 'MISS')),
    first_name              VARCHAR(64)  NOT NULL,
    last_name               VARCHAR(64)  NOT NULL,
    gender                  CHAR(1)      NOT NULL CHECK (gender IN ('M', 'F')),
    date_of_birth           DATE         NOT NULL,
    nationality             CHAR(2)      NOT NULL,
    document_type           VARCHAR(24)  NULL CHECK (document_type IN ('NATIONAL_ID', 'PASSPORT', 'BIRTH_CERTIFICATE')),
    document_number         VARCHAR(32)  NULL,
    document_expiry         DATE         NULL,
    infant_of_passenger_id  UUID         NULL REFERENCES passengers(id),
    created_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    -- Em bé (INF) không có ghế riêng, phải đi kèm một người lớn
    CONSTRAINT ck_passengers_infant CHECK ((passenger_type = 'INF') = (infant_of_passenger_id IS NOT NULL)),
    CONSTRAINT ck_passengers_document CHECK ((document_type IS NULL) = (document_number IS NULL))
);

CREATE INDEX idx_passengers_booking ON passengers (booking_id);
CREATE UNIQUE INDEX uq_passengers_one_infant_per_adult
    ON passengers (infant_of_passenger_id) WHERE infant_of_passenger_id IS NOT NULL;

-- ---------------------------------------------------------------------------
-- Vé điện tử: mỗi hành khách một vé cho mỗi hãng trong hành trình
-- ---------------------------------------------------------------------------
CREATE TABLE tickets (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    booking_id     UUID         NOT NULL REFERENCES bookings(id),
    passenger_id   UUID         NOT NULL REFERENCES passengers(id),
    airline_id     UUID         NOT NULL REFERENCES airlines(id),
    ticket_number  CHAR(13)     NOT NULL UNIQUE CHECK (ticket_number ~ '^[0-9]{13}$'),
    status         VARCHAR(16)  NOT NULL DEFAULT 'ISSUED'
        CHECK (status IN ('ISSUED', 'VOID', 'REFUNDED', 'EXCHANGED')),
    issued_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    voided_at      TIMESTAMPTZ  NULL,
    refunded_at    TIMESTAMPTZ  NULL,
    created_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_tickets_passenger_airline UNIQUE (booking_id, passenger_id, airline_id)
);

-- ---------------------------------------------------------------------------
-- Chặng của từng hành khách (coupon): hành khách, chặng, vé, cơ cấu giá
-- ---------------------------------------------------------------------------
ALTER TABLE booking_items RENAME COLUMN fare_price TO base_fare;

ALTER TABLE booking_items
    ADD COLUMN passenger_id   UUID        NOT NULL REFERENCES passengers(id),
    ADD COLUMN segment_no     SMALLINT    NOT NULL CHECK (segment_no > 0),
    ADD COLUMN booking_class  CHAR(1)     NOT NULL CHECK (booking_class ~ '^[A-Z]$'),
    ADD COLUMN ticket_id      UUID        NULL REFERENCES tickets(id),
    ADD COLUMN coupon_status  VARCHAR(16) NOT NULL DEFAULT 'OPEN'
        CHECK (coupon_status IN ('OPEN', 'CHECKED_IN', 'BOARDED', 'FLOWN', 'VOID', 'REFUNDED', 'EXCHANGED')),
    ADD COLUMN vat_amount     NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (vat_amount >= 0),
    ADD COLUMN airport_fee    NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (airport_fee >= 0),
    ADD COLUMN security_fee   NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (security_fee >= 0),
    ADD COLUMN service_fee    NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (service_fee >= 0),
    ADD CONSTRAINT fk_booking_items_booking   FOREIGN KEY (booking_id) REFERENCES bookings(id),
    -- Hạng vé phải được bán trên đúng chuyến này (cũng đảm bảo cùng hãng)
    ADD CONSTRAINT fk_booking_items_inventory FOREIGN KEY (flight_id, fare_class_id)
        REFERENCES flight_fare_inventory (flight_id, fare_class_id),
    ADD CONSTRAINT uq_booking_items_passenger_flight UNIQUE (booking_id, passenger_id, flight_id);

ALTER TABLE booking_items
    ADD COLUMN total_amount NUMERIC(12,2) GENERATED ALWAYS AS
        (base_fare + vat_amount + airport_fee + security_fee + service_fee + baggage_price) STORED;

CREATE INDEX idx_booking_items_passenger ON booking_items (passenger_id);
CREATE INDEX idx_booking_items_ticket ON booking_items (ticket_id);
