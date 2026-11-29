from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.device_token import DeviceToken
from app.models.user import User
from app.schemas.device_token import (
    DeviceTokenRegisterRequest,
    DeviceTokenResponse,
    DeviceTokenStatusMessage,
    DeviceTokenUnregisterRequest,
)

router = APIRouter(tags=["Device Tokens"])


@router.post(
    "/register",
    response_model=DeviceTokenResponse,
    status_code=status.HTTP_200_OK,
    summary="Register or update an FCM device token",
)
async def register_device_token(
    request: DeviceTokenRegisterRequest,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> DeviceTokenResponse:
    """Registers an FCM token for the authenticated user.

    If the token already exists (e.g. from a previous login or another account
    on the same device), its user association is updated and reactivated,
    preventing duplicate token records.
    """
    token_str = request.token.strip()
    platform_str = request.platform.strip().lower()

    stmt = select(DeviceToken).where(DeviceToken.token == token_str)
    result = await db.execute(stmt)
    existing_device = result.scalar_one_or_none()

    if existing_device:
        # Reassign to current user, update platform, and reactivate
        existing_device.user_id = current_user.id
        existing_device.platform = platform_str
        existing_device.is_active = True
        await db.commit()
        await db.refresh(existing_device)
        return DeviceTokenResponse.model_validate(existing_device)

    # Create brand new token record
    new_device = DeviceToken(
        user_id=current_user.id,
        token=token_str,
        platform=platform_str,
        is_active=True,
    )
    db.add(new_device)
    await db.commit()
    await db.refresh(new_device)
    return DeviceTokenResponse.model_validate(new_device)


@router.post(
    "/unregister",
    response_model=DeviceTokenStatusMessage,
    status_code=status.HTTP_200_OK,
    summary="Deactivate an FCM device token",
)
async def unregister_device_token(
    request: DeviceTokenUnregisterRequest,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> DeviceTokenStatusMessage:
    """Deactivates a device token belonging to the authenticated user.

    Returns HTTP 404 if the token does not exist or belongs to another user,
    preventing unauthorized deactivation of foreign devices.
    """
    token_str = request.token.strip()

    stmt = select(DeviceToken).where(
        DeviceToken.token == token_str,
        DeviceToken.user_id == current_user.id,
    )
    result = await db.execute(stmt)
    device = result.scalar_one_or_none()

    if not device:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Device token not found for this user.",
        )

    device.is_active = False
    await db.commit()

    return DeviceTokenStatusMessage(
        status="success",
        message="Device token unregistered successfully.",
    )
