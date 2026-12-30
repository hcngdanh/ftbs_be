package com.ftbs.airline;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

import java.math.BigDecimal;
import java.util.UUID;

@Entity
@Table(name = "fare_classes")
public class FareClass {

    @Id
    private UUID id;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "airline_id", nullable = false)
    private Airline airline;

    @Column(nullable = false, length = 32)
    private String code;

    @Column(nullable = false, length = 64)
    private String name;

    @Enumerated(EnumType.STRING)
    @Column(name = "cabin_class", nullable = false, length = 16)
    private CabinClass cabinClass;

    @Column(name = "carry_on_kg", nullable = false)
    private int carryOnKg;

    @Column(name = "carry_on_pieces", nullable = false)
    private int carryOnPieces;

    @Column(name = "checked_baggage_kg", nullable = false)
    private int checkedBaggageKg;

    @Column(name = "checked_baggage_pieces", nullable = false)
    private int checkedBaggagePieces;

    @Column(nullable = false)
    private boolean refundable;

    @Column(name = "refund_fee", precision = 12, scale = 2)
    private BigDecimal refundFee;

    @Column(name = "change_fee", precision = 12, scale = 2)
    private BigDecimal changeFee;

    @Column(name = "no_show_fee", precision = 12, scale = 2)
    private BigDecimal noShowFee;

    @Column(nullable = false)
    private boolean active;

    protected FareClass() {
    }

    public UUID getId() {
        return id;
    }

    public Airline getAirline() {
        return airline;
    }

    public String getCode() {
        return code;
    }

    public String getName() {
        return name;
    }

    public CabinClass getCabinClass() {
        return cabinClass;
    }

    public int getCarryOnKg() {
        return carryOnKg;
    }

    public int getCarryOnPieces() {
        return carryOnPieces;
    }

    public int getCheckedBaggageKg() {
        return checkedBaggageKg;
    }

    public int getCheckedBaggagePieces() {
        return checkedBaggagePieces;
    }

    public boolean isRefundable() {
        return refundable;
    }

    public BigDecimal getRefundFee() {
        return refundFee;
    }

    public BigDecimal getChangeFee() {
        return changeFee;
    }

    public BigDecimal getNoShowFee() {
        return noShowFee;
    }

    public boolean isActive() {
        return active;
    }
}
