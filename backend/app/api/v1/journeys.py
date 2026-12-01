from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.api.deps import get_current_user
from app.api.v1.emergencies import _normalize_phone
from app.db.session import get_db
from app.models.journey import Journey, JourneyStatus
from app.models.trusted_contact import TrustedContact
from app.models.user import User
from app.schemas.journey import JourneyCreate, JourneyResponse
from app.services.journey_notification_service import (
    notify_trusted_contacts_of_journey_event,
)

router = APIRouter(tags=["Safe Journeys"])

_ONGOING_STATUSES = (
    JourneyStatus.ACTIVE.value,
    JourneyStatus.OVERDUE.value,
)


def _to_journey_response(journey: Journey, sender_name: str | None = None) -> JourneyResponse:
    resp = JourneyResponse.model_validate(journey)
    if sender_name:
        resp.sender_name = sender_name
    elif getattr(journey, "user", None) is not None:
        resp.sender_name = journey.user.full_name
    return resp


@router.post(
    "",
    response_model=JourneyResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Start a new safe journey",
)
@router.post(
    "/",
    response_model=JourneyResponse,
    status_code=status.HTTP_201_CREATED,
    include_in_schema=False,
)
async def create_journey(
    journey_in: JourneyCreate,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> JourneyResponse:
    """Create and start a new Safe Journey for the authenticated user.

    Prevents multiple concurrent ongoing journeys (ACTIVE or OVERDUE).
    Dispatches a ``journey_started`` FCM notification after DB commit.
    """
    now_utc = datetime.now(timezone.utc)
    if journey_in.expected_arrival_time <= now_utc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Expected arrival time must be in the future (UTC).",
        )

    stmt = select(Journey).where(
        Journey.user_id == current_user.id,
        Journey.status.in_(_ONGOING_STATUSES),
    )
    result = await db.execute(stmt)
    existing_ongoing = result.scalar_one_or_none()
    if existing_ongoing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "An active or overdue journey is already in progress. "
                "Please confirm safe arrival or cancel it before starting a new one."
            ),
        )

    new_journey = Journey(
        user_id=current_user.id,
        destination=journey_in.destination,
        destination_latitude=journey_in.destination_latitude,
        destination_longitude=journey_in.destination_longitude,
        expected_arrival_time=journey_in.expected_arrival_time,
        started_at=now_utc,
        status=JourneyStatus.ACTIVE.value,
    )
    db.add(new_journey)
    await db.commit()
    await db.refresh(new_journey)

    background_tasks.add_task(
        notify_trusted_contacts_of_journey_event,
        sender_id=current_user.id,
        sender_full_name=current_user.full_name,
        sender_phone=current_user.phone_number,
        journey_id=new_journey.id,
        event_type="journey_started",
        destination=new_journey.destination,
        expected_arrival_time=new_journey.expected_arrival_time,
    )

    return _to_journey_response(new_journey, sender_name=current_user.full_name)


@router.get(
    "/active",
    response_model=JourneyResponse,
    status_code=status.HTTP_200_OK,
    summary="Retrieve current active or overdue journey",
)
async def get_active_journey(
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> JourneyResponse:
    """Retrieve the authenticated user's current ongoing journey (ACTIVE or OVERDUE)."""
    stmt = (
        select(Journey)
        .where(
            Journey.user_id == current_user.id,
            Journey.status.in_(_ONGOING_STATUSES),
        )
        .order_by(Journey.created_at.desc())
        .limit(1)
    )
    result = await db.execute(stmt)
    active_journey = result.scalar_one_or_none()
    if not active_journey:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No active journey found for this user.",
        )
    return _to_journey_response(active_journey, sender_name=current_user.full_name)


@router.get(
    "",
    response_model=list[JourneyResponse],
    status_code=status.HTTP_200_OK,
    summary="Retrieve journey history",
)
@router.get(
    "/",
    response_model=list[JourneyResponse],
    status_code=status.HTTP_200_OK,
    include_in_schema=False,
)
async def get_journey_history(
    limit: int = Query(20, ge=1, le=100, description="Maximum number of journeys to return"),
    offset: int = Query(0, ge=0, description="Number of journeys to skip"),
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> list[JourneyResponse]:
    """Retrieve the authenticated user's journey history with pagination."""
    stmt = (
        select(Journey)
        .where(Journey.user_id == current_user.id)
        .order_by(Journey.created_at.desc())
        .limit(limit)
        .offset(offset)
    )
    result = await db.execute(stmt)
    journeys = result.scalars().all()
    return [
        _to_journey_response(journey, sender_name=current_user.full_name)
        for journey in journeys
    ]


@router.get(
    "/{journey_id}",
    response_model=JourneyResponse,
    status_code=status.HTTP_200_OK,
    summary="Get journey details by ID",
)
async def get_journey_details(
    journey_id: UUID,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> JourneyResponse:
    """Allow the journey owner or an authorized trusted contact to view journey details."""
    stmt = (
        select(Journey)
        .options(selectinload(Journey.user))
        .where(Journey.id == journey_id)
    )
    result = await db.execute(stmt)
    journey = result.scalar_one_or_none()
    if not journey:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Journey not found.",
        )

    if journey.user_id != current_user.id:
        stmt_contacts = select(TrustedContact).where(
            TrustedContact.user_id == journey.user_id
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
                detail="Not authorized to view this journey.",
            )

    return _to_journey_response(
        journey,
        sender_name=current_user.full_name if journey.user_id == current_user.id else None,
    )


@router.patch(
    "/{journey_id}/complete",
    response_model=JourneyResponse,
    status_code=status.HTTP_200_OK,
    summary="Confirm safe arrival for a journey",
)
async def complete_journey(
    journey_id: UUID,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> JourneyResponse:
    """Confirm safe arrival for an ACTIVE or OVERDUE journey belonging to the user."""
    stmt = select(Journey).where(
        Journey.id == journey_id,
        Journey.user_id == current_user.id,
    )
    result = await db.execute(stmt)
    journey = result.scalar_one_or_none()

    if not journey:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Journey not found.",
        )

    if journey.status not in _ONGOING_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"Cannot complete journey with status '{journey.status}'. "
                "Only ACTIVE or OVERDUE journeys can be marked completed."
            ),
        )

    now_utc = datetime.now(timezone.utc)
    journey.status = JourneyStatus.COMPLETED.value
    journey.completed_at = now_utc
    await db.commit()
    await db.refresh(journey)

    background_tasks.add_task(
        notify_trusted_contacts_of_journey_event,
        sender_id=current_user.id,
        sender_full_name=current_user.full_name,
        sender_phone=current_user.phone_number,
        journey_id=journey.id,
        event_type="journey_completed",
        destination=journey.destination,
        expected_arrival_time=journey.expected_arrival_time,
    )

    return _to_journey_response(journey, sender_name=current_user.full_name)


@router.patch(
    "/{journey_id}/cancel",
    response_model=JourneyResponse,
    status_code=status.HTTP_200_OK,
    summary="Cancel an active or overdue journey",
)
async def cancel_journey(
    journey_id: UUID,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
) -> JourneyResponse:
    """Cancel an ACTIVE or OVERDUE journey belonging to the current user."""
    stmt = select(Journey).where(
        Journey.id == journey_id,
        Journey.user_id == current_user.id,
    )
    result = await db.execute(stmt)
    journey = result.scalar_one_or_none()

    if not journey:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Journey not found.",
        )

    if journey.status not in _ONGOING_STATUSES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"Cannot cancel journey with status '{journey.status}'. "
                "Only ACTIVE or OVERDUE journeys can be cancelled."
            ),
        )

    journey.status = JourneyStatus.CANCELLED.value
    await db.commit()
    await db.refresh(journey)

    background_tasks.add_task(
        notify_trusted_contacts_of_journey_event,
        sender_id=current_user.id,
        sender_full_name=current_user.full_name,
        sender_phone=current_user.phone_number,
        journey_id=journey.id,
        event_type="journey_cancelled",
        destination=journey.destination,
        expected_arrival_time=journey.expected_arrival_time,
    )

    return _to_journey_response(journey, sender_name=current_user.full_name)
