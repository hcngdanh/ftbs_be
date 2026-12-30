package com.ftbs.flight;

import com.ftbs.airline.Airline;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "flights")
public class Flight {

    @Id
    private UUID id;

    @Column(name = "flight_code", nullable = false, length = 32)
    private String flightCode;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "airline_id", nullable = false)
    private Airline airline;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(nullable = false, length = 3)
    private String origin;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(nullable = false, length = 3)
    private String destination;

    @Column(name = "departure_at", nullable = false)
    private Instant departureAt;

    @Column(name = "arrival_at", nullable = false)
    private Instant arrivalAt;

    @Column(name = "departure_terminal", length = 8)
    private String departureTerminal;

    @Column(name = "arrival_terminal", length = 8)
    private String arrivalTerminal;

    @Column(name = "aircraft_type", nullable = false, length = 16)
    private String aircraftType;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private FlightStatus status;

    protected Flight() {
    }

    public FlightStatus getStatus() {
        return status;
    }

    public UUID getId() {
        return id;
    }

    public String getFlightCode() {
        return flightCode;
    }

    public Airline getAirline() {
        return airline;
    }

    public String getOrigin() {
        return origin;
    }

    public String getDestination() {
        return destination;
    }

    public Instant getDepartureAt() {
        return departureAt;
    }

    public Instant getArrivalAt() {
        return arrivalAt;
    }

    public String getDepartureTerminal() {
        return departureTerminal;
    }

    public String getArrivalTerminal() {
        return arrivalTerminal;
    }

    public String getAircraftType() {
        return aircraftType;
    }
}
