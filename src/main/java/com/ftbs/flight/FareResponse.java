package com.ftbs.flight;

import com.ftbs.airline.CabinClass;
import com.ftbs.airline.FareClass;

import java.math.BigDecimal;

public record FareResponse(
        String fareClass,
        String name,
        CabinClass cabinClass,
        String bookingClass,
        BigDecimal baseFare,
        int availableSeats,
        Baggage carryOn,
        Baggage checkedBaggage,
        boolean refundable,
        BigDecimal refundFee,
        BigDecimal changeFee) {

    public record Baggage(int pieces, int weightKg) {
    }

    static FareResponse from(FlightFareInventory inventory) {
        FareClass fc = inventory.getFareClass();
        return new FareResponse(
                fc.getCode(),
                fc.getName(),
                fc.getCabinClass(),
                inventory.getBookingClass(),
                inventory.getBaseFare(),
                inventory.getAvailableSeats(),
                new Baggage(fc.getCarryOnPieces(), fc.getCarryOnKg()),
                new Baggage(fc.getCheckedBaggagePieces(), fc.getCheckedBaggageKg()),
                fc.isRefundable(),
                fc.getRefundFee(),
                fc.getChangeFee());
    }
}
