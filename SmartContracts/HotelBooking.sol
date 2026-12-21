// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract HotelBooking {
    address public owner;

    constructor() {
        owner = msg.sender; // The wallet that deploys the contract is the hotel admin
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "Not authorized");
        _;
    }

    enum BookingStatus { Booked, CheckedIn, CheckedOut, Cancelled, NoShow }

    struct Room {
        uint256 roomId;
        uint256 pricePerNight; // in wei
        bool exists;
        bool isMaintenance;
    }

    struct Ticket {
        uint256 ticketId;
        uint256 roomId;
        address guest;        // Who holds the ticket (can be different from payer)
        uint256 checkInDay;   // Unix timestamp / 86400
        uint256 checkOutDay;
        uint256 amountPaid;
        uint256 extraGuests;
        BookingStatus status;
    }

    uint256 public nextTicketId = 1;
    uint256 public minNights = 1;
    uint256 public maxNights = 30;
    uint256 public extraGuestFee = 0.001 ether; // Adjustable per night fee

    mapping(uint256 => Room) public rooms;
    mapping(uint256 => Ticket) public tickets;
    // roomId => dayNumber => isBooked?
    mapping(uint256 => mapping(uint256 => bool)) public isNightBooked;
    // Keep track of ticket IDs for a wallet ("My Bookings")
    mapping(address => uint256[]) public guestTickets;

    event TicketCreated(uint256 indexed ticketId, uint256 indexed roomId, address indexed guest);
    event StatusChanged(uint256 indexed ticketId, BookingStatus newStatus);

    function addRoom(uint256 _roomId, uint256 _pricePerNight) external onlyOwner {
        require(!rooms[_roomId].exists, "Room already exists");
        rooms[_roomId] = Room({
            roomId: _roomId,
            pricePerNight: _pricePerNight,
            exists: true,
            isMaintenance: false
        });
    }

    function setMaintenance(uint256 _roomId, bool _status) external onlyOwner {
        require(rooms[_roomId].exists, "Room does not exist");
        rooms[_roomId].isMaintenance = _status;
    }

    function bookRoom(
        uint256 _roomId,
        uint256 _checkInDay,
        uint256 _checkOutDay,
        uint256 _extraGuests,
        address _beneficiary // Pass msg.sender if booking for yourself
    ) external payable returns (uint256) {
        Room storage room = rooms[_roomId];
        require(room.exists, "Room does not exist");
        require(!room.isMaintenance, "Room under maintenance");

        uint256 nights = _checkOutDay - _checkInDay;
        require(nights >= minNights && nights <= maxNights, "Invalid stay length");
        require(_checkInDay >= block.timestamp / 86400, "Cannot book past dates");

        // 1. Check availability for every single night
        for (uint256 d = _checkInDay; d < _checkOutDay; d++) {
            require(!isNightBooked[_roomId][d], "One or more nights already booked");
        }

        // 2. Verify payment
        uint256 totalCost = (room.pricePerNight + (_extraGuests * extraGuestFee)) * nights;
        require(msg.value == totalCost, "Incorrect ETH sent");

        // 3. Mark nights as booked (Effects before Interactions)
        for (uint256 d = _checkInDay; d < _checkOutDay; d++) {
            isNightBooked[_roomId][d] = true;
        }

        // 4. Create ticket
        uint256 ticketId = nextTicketId++;
        address guestAddress = _beneficiary == address(0) ? msg.sender : _beneficiary;

        tickets[ticketId] = Ticket({
            ticketId: ticketId,
            roomId: _roomId,
            guest: guestAddress,
            checkInDay: _checkInDay,
            checkOutDay: _checkOutDay,
            amountPaid: msg.value,
            extraGuests: _extraGuests,
            status: BookingStatus.Booked
        });

        guestTickets[guestAddress].push(ticketId);
        emit TicketCreated(ticketId, _roomId, guestAddress);
        return ticketId;
    }

    function checkIn(uint256 _ticketId) external onlyOwner {
        Ticket storage t = tickets[_ticketId];
        require(t.status == BookingStatus.Booked, "Cannot check in");
        t.status = BookingStatus.CheckedIn;
        emit StatusChanged(_ticketId, BookingStatus.CheckedIn);
    }

    function checkOutAndWithdraw(uint256 _ticketId) external onlyOwner {
        Ticket storage t = tickets[_ticketId];
        require(t.status == BookingStatus.CheckedIn, "Guest not checked in");
        
        // Update state BEFORE sending money (CEI pattern)
        t.status = BookingStatus.CheckedOut;
        uint256 payout = t.amountPaid;
        t.amountPaid = 0;

        (bool sent, ) = payable(owner).call{value: payout}("");
        require(sent, "Payout failed");
        emit StatusChanged(_ticketId, BookingStatus.CheckedOut);
    }

    function markNoShow(uint256 _ticketId) external onlyOwner {
        Ticket storage t = tickets[_ticketId];
        require(t.status == BookingStatus.Booked, "Invalid status");
        require(block.timestamp / 86400 > t.checkInDay, "Check-in day not passed");

        t.status = BookingStatus.NoShow;
        uint256 payout = t.amountPaid;
        t.amountPaid = 0;

        (bool sent, ) = payable(owner).call{value: payout}("");
        require(sent, "Payout failed");
        emit StatusChanged(_ticketId, BookingStatus.NoShow);
    }

    function cancelBooking(uint256 _ticketId) external {
        Ticket storage t = tickets[_ticketId];
        require(msg.sender == t.guest, "Not the ticket holder");
        require(t.status == BookingStatus.Booked, "Cannot cancel");

        // Free up the nights
        for (uint256 d = t.checkInDay; d < t.checkOutDay; d++) {
            isNightBooked[t.roomId][d] = false;
        }

        uint256 today = block.timestamp / 86400;
        uint256 daysLeft = t.checkInDay > today ? t.checkInDay - today : 0;

        // Tiered refund: >=7 days (100%), 3-6 days (50%), <3 days (0%)
        uint256 refundAmount = 0;
        if (daysLeft >= 7) {
            refundAmount = t.amountPaid;
        } else if (daysLeft >= 3) {
            refundAmount = t.amountPaid / 2;
        }

        uint256 hotelKeep = t.amountPaid - refundAmount;

        // Effects before Interactions
        t.status = BookingStatus.Cancelled;
        t.amountPaid = 0;

        if (refundAmount > 0) {
            (bool s1, ) = payable(t.guest).call{value: refundAmount}("");
            require(s1, "Refund failed");
        }
        if (hotelKeep > 0) {
            (bool s2, ) = payable(owner).call{value: hotelKeep}("");
            require(s2, "Hotel transfer failed");
        }

        emit StatusChanged(_ticketId, BookingStatus.Cancelled);
    }

    function getTicket(uint256 _ticketId) external view returns (Ticket memory) {
        return tickets[_ticketId];
    }

    function getMyTickets(address _guest) external view returns (uint256[] memory) {
        return guestTickets[_guest];
    }
}