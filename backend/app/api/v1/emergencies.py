import re
from uuid import UUID
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.emergency import Emergency, EmergencyStatus
from app.models.trusted_contact import TrustedContact
from app.models.user import User
from app.schemas.emergency import (
    EmergencyCreate,
    EmergencyResponse,
)
from app.services.sos_notification_service import (
    notify_trusted_contacts_of_cancellation,
    notify_trusted_contacts_of_sos,
)

router = APIRouter(tags=["Emergencies / SOS"])


@router.post(
    "",
    response_model=EmergencyResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Create a new SOS emergency",
)
@router.post(
    "/",
    response_model=EmergencyResponse,
    status_code=status.HTTP_201_CREATED,
    include_in_schema=False,
)
async def create_emergency(
    emergency_in: EmergencyCreate,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> EmergencyResponse:
    """Create a new SOS emergency.

    Prevents duplicate active emergencies for the same user.
    After persisting the emergency, enqueues an FCM notification dispatch
    as a background task so the response is never delayed by Firebase.
    """
    # Check if user already has an active emergency
    stmt = select(Emergency).where(
        Emergency.user_id == current_user.id,
        Emergency.status == EmergencyStatus.ACTIVE.value,
    )
    result = await db.execute(stmt)
    existing_active = result.scalar_one_or_none()
    if existing_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An active emergency already exists for this user. Please resolve or cancel it before initiating a new one.",
        )

    new_emergency = Emergency(
        user_id=current_user.id,
        latitude=emergency_in.latitude,
        longitude=emergency_in.longitude,
        location_accuracy=emergency_in.location_accuracy,
        status=EmergencyStatus.ACTIVE.value,
        emergency_message=emergency_in.emergency_message.strip() if emergency_in.emergency_message else None,
    )
    db.add(new_emergency)
    await db.commit()
    await db.refresh(new_emergency)

    # Enqueue FCM notification to trusted contacts in the background.
    # Passes only plain scalar values — no ORM objects — so the background
    # task can open its own session safely after the request session closes.
    background_tasks.add_task(
        notify_trusted_contacts_of_sos,
        sender_id=current_user.id,
        sender_full_name=current_user.full_name,
        sender_phone=current_user.phone_number,
        emergency_id=new_emergency.id,
        latitude=new_emergency.latitude,
        longitude=new_emergency.longitude,
    )

    return EmergencyResponse.model_validate(new_emergency)


@router.get(
    "/active",
    response_model=EmergencyResponse,
    status_code=status.HTTP_200_OK,
    summary="Retrieve current active emergency",
)
async def get_active_emergency(
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> EmergencyResponse:
    """Retrieve the authenticated user's active emergency, if one exists."""
    stmt = select(Emergency).where(
        Emergency.user_id == current_user.id,
        Emergency.status == EmergencyStatus.ACTIVE.value,
    )
    result = await db.execute(stmt)
    active_emergency = result.scalar_one_or_none()
    if not active_emergency:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No active emergency found for this user.",
        )
    return EmergencyResponse.model_validate(active_emergency)


@router.get(
    "",
    response_model=list[EmergencyResponse],
    status_code=status.HTTP_200_OK,
    summary="Retrieve emergency history",
)
@router.get(
    "/",
    response_model=list[EmergencyResponse],
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def get_emergency_history(
    limit: int = Query(20, ge=1, le=100, description="Maximum number of emergencies to return"),
    offset: int = Query(0, ge=0, description="Number of emergencies to skip"),
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[EmergencyResponse]:
    """Retrieve the authenticated user's emergency history with pagination."""
    stmt = (
        select(Emergency)
        .where(Emergency.user_id == current_user.id)
        .order_by(Emergency.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    result = await db.execute(stmt)
    emergencies = result.scalars().all()
    return [EmergencyResponse.model_validate(e) for e in emergencies]


@router.patch(
    "/{emergency_id}/cancel",
    response_model=EmergencyResponse,
    status_code=status.HTTP_200_OK,
    summary="Cancel an active emergency",
)
async def cancel_emergency(
    emergency_id: UUID,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> EmergencyResponse:
    """Cancel an active emergency belonging to the current user.

    Returns HTTP 404 if the emergency is not found or does not belong to the user.
    Returns HTTP 400 if the emergency is already cancelled or resolved.
    Dispatches FCM cancellation notifications to trusted contacts in the background.
    """
    stmt = select(Emergency).where(
        Emergency.id == emergency_id,
        Emergency.user_id == current_user.id,
    )
    result = await db.execute(stmt)
    emergency = result.scalar_one_or_none()

    if not emergency:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Emergency not found.",
        )

    if emergency.status != EmergencyStatus.ACTIVE.value:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Cannot cancel emergency with status '{emergency.status}'. Only ACTIVE emergencies can be cancelled.",
        )

    emergency.status = EmergencyStatus.CANCELLED.value
    await db.commit()
    await db.refresh(emergency)

    # Enqueue background notification to notify same trusted contacts of cancellation
    background_tasks.add_task(
        notify_trusted_contacts_of_cancellation,
        sender_id=current_user.id,
        sender_full_name=current_user.full_name,
        sender_phone=current_user.phone_number,
        emergency_id=emergency.id,
    )

    resp = EmergencyResponse.model_validate(emergency)
    resp.sender_name = current_user.full_name
    return resp


def _normalize_phone(phone: str) -> str:
    """Strip all non-digit characters for robust phone comparison."""
    return re.sub(r"\D", "", phone) if phone else ""


@router.get(
    "/{emergency_id}",
    response_model=EmergencyResponse,
    status_code=status.HTTP_200_OK,
    summary="Get emergency details by ID",
)
@router.get(
    "/{emergency_id}/shared",
    response_model=EmergencyResponse,
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def get_emergency_details(
    emergency_id: UUID,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> EmergencyResponse:
    """Allows the emergency owner OR an authorized trusted contact to view emergency details.

    Authorization rules:
    * If current_user owns the emergency -> 200 OK.
    * Otherwise, current_user must appear in the sender's trusted contacts list
      (matching by normalized phone number). Any other caller receives 403 Forbidden.

    The receiver stays logged in to their own account; credentials are never exposed.
    """
    stmt = (
        select(Emergency)
        .options(selectinload(Emergency.user))
        .where(Emergency.id == emergency_id)
    )
    result = await db.execute(stmt)
    emergency = result.scalar_one_or_none()
    if not emergency:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Emergency not found.",
        )

    # If requester is not the sender, verify they are in sender's trusted contacts
    if emergency.user_id != current_user.id:
        stmt_contacts = select(TrustedContact).where(
            TrustedContact.user_id == emergency.user_id
        )
        res_contacts = await db.execute(stmt_contacts)
        contacts = res_contacts.scalars().all()

        user_phone_norm = _normalize_phone(current_user.phone_number)
        is_trusted = (
            any(_normalize_phone(c.phone_number) == user_phone_norm for c in contacts)
            if user_phone_norm
            else False
        )

        if not is_trusted:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Not authorized to view this emergency.",
            )

    resp = EmergencyResponse.model_validate(emergency)
    if emergency.user:
        resp.sender_name = emergency.user.full_name
    elif emergency.user_id == current_user.id:
        resp.sender_name = current_user.full_name

    return resp
