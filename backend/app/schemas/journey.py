from datetime import datetime, timezone
import enum
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator


class JourneyStatus(str, enum.Enum):
    ACTIVE = "ACTIVE"
    COMPLETED = "COMPLETED"
    CANCELLED = "CANCELLED"
    OVERDUE = "OVERDUE"


class JourneyCreate(BaseModel):
    destination: str = Field(
        ...,
        min_length=1,
        max_length=500,
        description="Destination name or address for the safe journey",
    )
    destination_latitude: float | None = Field(
        default=None,
        ge=-90.0,
        le=90.0,
        description="Optional destination latitude between -90.0 and 90.0",
    )
    destination_longitude: float | None = Field(
        default=None,
        ge=-180.0,
        le=180.0,
        description="Optional destination longitude between -180.0 and 180.0",
    )
    expected_arrival_time: datetime = Field(
        ...,
        description="Expected arrival date/time (timezone-aware ISO-8601, normalized to UTC)",
    )

    @field_validator("destination")
    @classmethod
    def validate_destination(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("Destination cannot be empty or whitespace only.")
        return cleaned

    @field_validator("expected_arrival_time")
    @classmethod
    def validate_expected_arrival_time(cls, value: datetime) -> datetime:
        if value.tzinfo is None or value.utcoffset() is None:
            raise ValueError(
                "expected_arrival_time must include a timezone offset (e.g., 'Z' or '+00:00') in UTC."
            )
        utc_eta = value.astimezone(timezone.utc)
        if utc_eta <= datetime.now(timezone.utc):
            raise ValueError("expected_arrival_time must be in the future (UTC).")
        return utc_eta

    @model_validator(mode="after")
    def validate_coordinates_pair(self) -> "JourneyCreate":
        has_lat = self.destination_latitude is not None
        has_lon = self.destination_longitude is not None
        if has_lat != has_lon:
            raise ValueError(
                "Both destination_latitude and destination_longitude must be provided together."
            )
        return self


class JourneyResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    user_id: UUID
    destination: str
    destination_latitude: float | None
    destination_longitude: float | None
    expected_arrival_time: datetime
    started_at: datetime
    completed_at: datetime | None
    status: JourneyStatus
    created_at: datetime
    updated_at: datetime
    sender_name: str | None = None
