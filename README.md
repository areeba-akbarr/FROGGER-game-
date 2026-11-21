# 🐸 FROGGER – Intel 8088 Assembly Language Game

A fully playable **Frogger-inspired arcade game** developed in Intel 8088 Assembly Language using NASM. This project was developed as part of the Computer Organization and Assembly Language (COAL) course for Fall 2026.

The game recreates the classic Frogger experience in DOS text mode, featuring animated vehicles, real-time keyboard input, countdown timers, collision detection, multiple difficulty levels, and custom-designed graphical screens.

---

## 🎮 Game Overview

The objective is simple: guide the frog safely across six lanes of moving traffic and reach all three home slots at the top of the screen.

Avoid incoming vehicles, manage your remaining time, and complete all three home slots to advance to the next level. Each new level increases the difficulty by making the traffic progressively faster.

You have **3 lives** and **30 seconds per crossing**. Every successful home landing rewards you with 50 points plus your remaining time.

## ✨ Features

- **Custom Graphical Interface:** Colorful DOS text-mode graphics using custom character sprites, block characters, and VGA text-mode video memory.
- **Animated Vehicles:** Six traffic lanes with four vehicles per lane, featuring different colors, directions, and movement speeds.
- **Real-Time Keyboard Controls:** Responsive frog movement using a custom keyboard interrupt service routine.
- **Interrupt-Driven Gameplay:** Hardware timer and keyboard interrupts manage game execution without continuous keyboard polling.
- **Collision Detection:** Detects collisions between the frog and moving vehicles, including vehicles wrapping around screen boundaries.
- **Countdown Timer:** Each crossing has a 30-second time limit.
- **Life System:** Three available lives, with automatic resets after collisions or time expiration.
- **Progressive Difficulty:** Completing all three home slots advances the player to a new level, increasing vehicle speeds.
- **Scoring System:** Earn 50 points plus remaining seconds for every successful landing.
- **Custom Splash Screen:** Dedicated introduction screen featuring a large FROGGER title, instructions, and project credits.
- **Pause and Exit Confirmation:** Press ESC to pause the game and choose whether to resume or exit.
- **Results Screen:** Displays final score, highest level reached, frogs rescued, and best score.
- **Replay Functionality:** Return to the home screen and start another game without restarting the program.

## 🕹️ Controls

| Key | Action |
|---|---|
| ↑ Up Arrow | Move frog upward |
| ↓ Down Arrow | Move frog downward |
| ← Left Arrow | Move frog left |
| → Right Arrow | Move frog right |
| ESC | Pause and open exit confirmation |
| Y | Confirm exit |
| N | Resume the game |
| ENTER | Return to the home screen after results |
| ESC (Results Screen) | Exit to DOS |

## 🏆 Scoring and Gameplay Rules

| Game Element | Description |
|---|---|
| Starting Lives | 3 |
| Crossing Time | 30 seconds |
| Home Slots | 3 |
| Points per Landing | 50 + remaining seconds |
| Level Progression | Fill all 3 home slots |
| Difficulty | Traffic becomes faster with each level |
| Losing a Life | Vehicle collision or timer expiration |

The frog returns to its starting position after losing a life or successfully reaching a home slot. Once all three home slots are filled, they reset for the next level.

## 🖥️ Technical Implementation

This project demonstrates several fundamental and advanced concepts of Intel 8088 Assembly Language programming.

### 1. Hardware Interrupts

- **INT 9 – Keyboard Interrupt:** A custom keyboard ISR reads hardware scan codes directly from port `0x60` and processes arrow-key input.
- **INT 8 – Timer Interrupt:** A custom timer ISR updates vehicle movement, game timing, and collision checks at approximately 18.2 ticks per second.
- Original interrupt vectors are saved, chained where necessary, and restored before program termination.

### 2. Software Interrupts

The project also uses BIOS and DOS software interrupts:

- `INT 16h` – Keyboard input and exit confirmation.
- `INT 10h` – BIOS video services, including cursor management.
- `INT 21h` – DOS program termination.

### 3. VGA Text-Mode Graphics

The game directly accesses VGA text-mode video memory at segment `B800h`.

Each screen cell consists of two bytes:
- Character byte.
- Attribute byte containing foreground and background colors.

Custom sprites, vehicles, the frog, borders, and graphical elements are rendered by directly writing to video memory.

### 4. Timer-Based Game Mechanics

The hardware timer controls the movement frequency of each traffic lane independently. Individual lane delays and counters allow different vehicles to move at different speeds.

The same timer interrupt maintains the countdown for each crossing.

### 5. Collision Detection and Game Logic

The game implements collision detection using the frog's screen coordinates and the positions of vehicles in each lane. It also accounts for vehicles wrapping around the screen edges.

### 6. Assembly Language Concepts

The implementation incorporates:

- 8088 registers and memory addressing.
- Stack operations and procedure calls.
- Parameter passing through the stack.
- Conditional and unconditional jumps.
- Hardware port I/O using `IN` and `OUT`.
- Interrupt vector table manipulation.
- String instructions (`LODSB`, `STOSW`, `REP MOVSW`, `REP STOSW`).
- BIOS and DOS interrupt services.
- Direct memory and video memory manipulation.

## 🛠️ Technologies and Tools

| Technology | Purpose |
|---|---|
| Intel 8088 Assembly | Core game implementation |
| NASM | Assembly and binary generation |
| DOSBox | DOS environment and game execution |
| VGA Text Mode | Direct screen rendering |
| BIOS / DOS Interrupts | Keyboard, video, and system services |

## 🚀 Installation and Execution

### Prerequisites

Make sure you have the following installed:

- NASM (Netwide Assembler).
- DOSBox or a compatible DOS emulator.
- The project source file (`frogger.asm`).

### Step 1: Clone the Repository

```bash
git clone https://github.com/YOUR-USERNAME/YOUR-REPOSITORY.git
```

### Step 2: Navigate to the Project Directory

```bash
cd YOUR-REPOSITORY
```

### Step 3: Assemble the Source Code

Run the following command:

```bash
nasm frogger.asm -f bin -o frogger.com
```

This generates a DOS `.COM` executable.

### Step 4: Run Using DOSBox

Open DOSBox and mount the project directory:

```dos
mount c /path/to/project
c:
```

Run the game:

```dos
frogger.com
```

The introduction screen will appear. Press any key to begin playing!

## 📂 Project Structure

```text
FROGGER/
│
├── frogger.asm       # Complete game source code
├── frogger.com       # Compiled DOS executable (generated)
└── README.md         # Project documentation
```

## 👨‍💻 Development Team

**Muhammad Hussain**  
**Areeba Akbar**

Computer Organization and Assembly Language (COAL)  
Fall 2026

## 🎓 Academic Project

Developed as part of the **Computer Organization and Assembly Language (COAL)** course.

The project demonstrates practical applications of Intel 8088 Assembly Language, including hardware interrupt handling, direct video memory manipulation, timer-driven execution, keyboard input processing, and low-level game development.

---

**Built with Assembly Language, powered by interrupts, and inspired by the classic Frogger arcade experience. 🐸**
