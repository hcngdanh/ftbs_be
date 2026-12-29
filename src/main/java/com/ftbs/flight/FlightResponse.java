package com.ftbs.flight;

import com.ftbs.common.config.AppTime;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

public record FlightResponse(
        UUID id,
        String flightCode,
        String airline,
        String origin,
        String destination,
        OffsetDateTime departureAt,
        BigDecimal price,
        int availableSeats) {

    static FlightResponse from(Flight flight) {
        return new FlightResponse(
                flight.getId(),
                flight.getFlightCode(),
                flight.airlineCode(),
                flight.getOrigin(),
                flight.getDestination(),
                flight.getDepartureAt().atZone(AppTime.ZONE).toOffsetDateTime(),
                flight.getBasePrice(),
                flight.getAvailableSeats());
    }
}
