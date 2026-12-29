CREATE EXTENSION IF NOT EXISTS pgcrypto;


-- 1. Chuyến bay & tồn kho ghế
CREATE TABLE flights (
                         id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                         flight_code       VARCHAR(32)  NOT NULL,
                         origin            CHAR(3)      NOT NULL,
                         destination       CHAR(3)      NOT NULL,
                         departure_at      TIMESTAMPTZ  NOT NULL,
                         base_price        NUMERIC(12,2) NOT NULL CHECK (base_price >= 0),
                         total_seats       INT          NOT NULL CHECK (total_seats > 0),
                         available_seats   INT          NOT NULL CHECK (available_seats >= 0 AND available_seats <= total_seats),
                         version           BIGINT       NOT NULL DEFAULT 0,
                         created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
                         updated_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- Phục vụ search theo chặng + ngày + cursor pagination
CREATE INDEX idx_flights_search_cursor
    ON flights (origin, destination, departure_at ASC, id ASC);

-- 2. Đơn giữ chỗ / đặt vé
CREATE TABLE bookings (
                          id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                          user_id           VARCHAR(64)  NOT NULL,
                          flight_id         UUID         NOT NULL REFERENCES flights(id),
                          seats_count       INT          NOT NULL CHECK (seats_count > 0),
                          status            VARCHAR(16)  NOT NULL CHECK (status IN ('HOLD', 'CONFIRMED', 'EXPIRED', 'CANCELLED')),
                          locked_price      NUMERIC(12,2) NOT NULL CHECK (locked_price >= 0),
                          expires_at        TIMESTAMPTZ  NOT NULL,
                          confirmed_at      TIMESTAMPTZ  NULL,
                          cancelled_at      TIMESTAMPTZ  NULL,
                          expired_at        TIMESTAMPTZ  NULL,
                          created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
                          updated_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

-- Lịch sử đặt vé theo user (keyset/cursor pagination)
CREATE INDEX idx_bookings_user_history
    ON bookings (user_id, created_at DESC, id DESC);

-- Expiry worker quét các HOLD sắp hết hạn
CREATE INDEX idx_bookings_hold_expiry
    ON bookings (status, expires_at ASC)
    WHERE status = 'HOLD';

-- 3. Lưu idempotency cho POST /hold, POST /confirm, webhook
CREATE TABLE idempotency_records (
                                     id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                                     idem_key          VARCHAR(128) NOT NULL,
                                     user_id           VARCHAR(64)  NOT NULL,
                                     endpoint          VARCHAR(128) NOT NULL,
                                     request_hash      CHAR(64)     NOT NULL, -- SHA-256 hex của payload
                                     response_status   INT          NOT NULL,
                                     response_body     JSONB        NOT NULL,
                                     created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
                                     expires_at        TIMESTAMPTZ  NOT NULL,

                                     CONSTRAINT uq_idempotency_scope UNIQUE (idem_key, user_id, endpoint)
);

-- Phục vụ job dọn record idempotency hết hạn
CREATE INDEX idx_idempotency_expires
    ON idempotency_records (expires_at ASC);

-- 4. Chống xử lý trùng webhook/IPN từ nhà cung cấp thanh toán
CREATE TABLE payment_events (
                                id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                                provider          VARCHAR(32)  NOT NULL,
                                provider_event_id VARCHAR(128) NOT NULL,
                                booking_id        UUID         NOT NULL REFERENCES bookings(id),
                                amount            NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
                                status            VARCHAR(32)  NOT NULL, -- PROCESSED, IGNORED_EXPIRED, FAILED
                                payload_hash      CHAR(64)     NOT NULL,
                                received_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW(),

                                CONSTRAINT uq_payment_provider_event UNIQUE (provider, provider_event_id)
);

CREATE INDEX idx_payment_events_booking
    ON payment_events (booking_id, received_at DESC);