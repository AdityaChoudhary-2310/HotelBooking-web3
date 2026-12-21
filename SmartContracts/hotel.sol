// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract HotelBooking {
    address public owner;

    constructor() {
        owner = msg.sender; // Deployer is the hotel admin
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "Not authorized");
        _;
    }

    struct Room {
        uint256 roomId;
        uint256 pricePerNight; // in wei
        bool exists;
    }

    struct Ticket {
        uint256 ticketId;
        uint256 roomId;
        address guest;
        uint256 checkInDay;   // Unix timestamp / 86400
        uint256 checkOutDay;
        uint256 amountPaid;
        uint256 extraGuests;
    }

    uint256 public nextTicketId = 1;
    uint256 public minNights = 1;
    uint256 public maxNights = 30;
    uint256 public extraGuestFee = 0.001 ether;

    mapping(uint256 => Room) public rooms;
    mapping(uint256 => Ticket) public tickets;
    // roomId => dayNumber => isBooked?
    mapping(uint256 => mapping(uint256 => bool)) public isNightBooked;

    event TicketCreated(uint256 indexed ticketId, uint256 indexed roomId, address indexed guest);

    function addRoom(uint256 _roomId, uint256 _pricePerNight) external onlyOwner {
        require(!rooms[_roomId].exists, "Room already exists");
        rooms[_roomId] = Room({
            roomId: _roomId,
            pricePerNight: _pricePerNight,
            exists: true
        });
    }

    function bookRoom(
        uint256 _roomId,
        uint256 _checkInDay,
        uint256 _checkOutDay,
        uint256 _extraGuests,
        address _beneficiary // Pass 0x000...000 or msg.sender if booking for yourself
    ) external payable returns (uint256) {
        Room storage room = rooms[_roomId];
        require(room.exists, "Room does not exist");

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

        // 3. Mark nights as booked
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
            extraGuests: _extraGuests
        });

        emit TicketCreated(ticketId, _roomId, guestAddress);
        return ticketId;
    }
}