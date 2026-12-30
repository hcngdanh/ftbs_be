package com.ftbs.flight;

import com.ftbs.common.config.AppTime;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;

public record FlightResponse(
        UUID id,
        String flightCode,
        String airline,
        String airlineName,
        String origin,
        String destination,
        OffsetDateTime departureAt,
        OffsetDateTime arrivalAt,
        long durationMinutes,
        String departureTerminal,
        String arrivalTerminal,
        String aircraftType,
        FlightStatus status,
        BigDecimal lowestFare,
        List<FareResponse> fares) {

    static FlightResponse from(Flight flight, List<FareResponse> fares) {
        return new FlightResponse(
                flight.getId(),
                flight.getFlightCode(),
                flight.getAirline().getCode(),
                flight.getAirline().getName(),
                flight.getOrigin(),
                flight.getDestination(),
                flight.getDepartureAt().atZone(AppTime.ZONE).toOffsetDateTime(),
                flight.getArrivalAt().atZone(AppTime.ZONE).toOffsetDateTime(),
                Duration.between(flight.getDepartureAt(), flight.getArrivalAt()).toMinutes(),
                flight.getDepartureTerminal(),
                flight.getArrivalTerminal(),
                flight.getAircraftType(),
                flight.getStatus(),
                fares.isEmpty() ? null : fares.getFirst().baseFare(),
                fares);
    }
}
