from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class DeviceTokenRegisterRequest(BaseModel):
    token: str = Field(
        ...,
        min_length=10,
        max_length=1024,
        description="FCM device registration token",
    )
    platform: str = Field(
        default="android",
        max_length=50,
        description="Device operating system/platform (e.g. android)",
    )


class DeviceTokenUnregisterRequest(BaseModel):
    token: str = Field(
        ...,
        min_length=10,
        max_length=1024,
        description="FCM device registration token to deactivate",
    )


class DeviceTokenResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    platform: str
    is_active: bool
    created_at: datetime
    updated_at: datetime


class DeviceTokenStatusMessage(BaseModel):
    status: str = "success"
    message: str
