package com.ftbs.flight;

import java.util.Set;

public enum FlightStatus {
    SCHEDULED,
    DELAYED,
    BOARDING,
    DEPARTED,
    ARRIVED,
    CANCELLED,
    DIVERTED;

    public static final Set<FlightStatus> BOOKABLE = Set.of(SCHEDULED, DELAYED);
}
