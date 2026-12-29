package com.ftbs.flight;

import com.ftbs.common.config.AppTime;
import jakarta.validation.constraints.AssertTrue;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import org.springframework.format.annotation.DateTimeFormat;

import java.time.LocalDate;
import java.util.Locale;

public record FlightSearchRequest(
        @NotNull @Pattern(regexp = "[A-Z]{3}", message = "must be a 3-letter IATA airport code")
        String origin,

        @NotNull @Pattern(regexp = "[A-Z]{3}", message = "must be a 3-letter IATA airport code")
        String destination,

        @NotNull @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
        LocalDate departureDate,

        @DateTimeFormat(iso = DateTimeFormat.ISO.DATE)
        LocalDate returnDate,

        TripType tripType,

        @Min(1) @Max(9)
        Integer passengers) {

    public FlightSearchRequest {
        origin = origin == null ? null : origin.trim().toUpperCase(Locale.ROOT);
        destination = destination == null ? null : destination.trim().toUpperCase(Locale.ROOT);
        tripType = tripType == null ? TripType.ONE_WAY : tripType;
        passengers = passengers == null ? 1 : passengers;
    }

    @AssertTrue(message = "must differ from origin")
    boolean isDestinationDifferent() {
        return origin == null || !origin.equals(destination);
    }

    @AssertTrue(message = "must not be in the past")
    boolean isDepartureDateNotPast() {
        return departureDate == null || !departureDate.isBefore(LocalDate.now(AppTime.ZONE));
    }

    @AssertTrue(message = "is required for ROUND_TRIP")
    boolean isReturnDatePresent() {
        return tripType != TripType.ROUND_TRIP || returnDate != null;
    }

    @AssertTrue(message = "must be on or after departureDate")
    boolean isReturnDateAfterDeparture() {
        return returnDate == null || departureDate == null || !returnDate.isBefore(departureDate);
    }

    @AssertTrue(message = "is only allowed for ROUND_TRIP")
    boolean isReturnDateOnlyForRoundTrip() {
        return returnDate == null || tripType == TripType.ROUND_TRIP;
    }
}
