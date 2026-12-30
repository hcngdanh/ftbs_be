package com.ftbs.airline;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

import java.util.UUID;

@Entity
@Table(name = "airlines")
public class Airline {

    @Id
    private UUID id;

    @Column(nullable = false, length = 8)
    private String code;

    @Column(nullable = false, length = 128)
    private String name;

    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "ticket_prefix", nullable = false, length = 3)
    private String ticketPrefix;

    protected Airline() {
    }

    public UUID getId() {
        return id;
    }

    public String getCode() {
        return code;
    }

    public String getName() {
        return name;
    }

    public String getTicketPrefix() {
        return ticketPrefix;
    }
}
