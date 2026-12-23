# Poketboy
A multi-player, turn-based, poker-like game with wacky items and rules that cause hijinks.
5-card draw.

## Notes
- Items are one-time consumables, while "trick" cards get shuffled back into the deck.
- Items in a player's inventory are hidden from other players.
- Purchased "trick" cards are dealt on top of, meaning that you get your five cards as well as the "trick" card. While dealt "trick" cards are considered as part of your 5.
- "Trick" cards that resolve are replaced with a new draw from the deck.

## Todo

### Card System
- [ ] Hand
    - [ ] Card States
- [ ] Card
    - [ ] Stats
    - [ ] "Normal" playing cards
    - [ ] "Trick" cards
        - [ ] Counterspell - Blocks an item or "trick" from being used.
        - [ ] No U - Redirect an item or trick targeting you back at its user.
        - [ ] Yoink! - Steal an item as another player attempts to use it.
        - [ ] Copycat - Duplicate the effect of the last item or trick played.
        - [ ] Butterfingers - Force another player to discard a random item.
        - [ ] Objection! - Cancel the most recent raise and return the additional chips.
        - [ ] Fine Print - Reverse the positive and negative outcomes of a chance-based item.
        - [ ] Second Opinion - Force a coin flip or dice roll to be repeated.
        - [ ] Sleight of Hand - Swap one of your cards with a random card from another player's hand.
        - [ ] Peekaboo - Force another player to reveal one random card to the table.
        - [ ] Silence! - Prevent a player from using items or tricks until the round ends.
        - [ ] Finders Keepers - Claim the next item discarded by another player.
        - [ ] Delayed Reaction - Delay the effect of an item or trick until its user's next turn.
        - [ ] Collateral Damage - Apply a single-target item or trick to an additional player of your choosing.
        - [ ] Out of Turn - Take your next turn immediately, skipping your regularly scheduled turn.
        - [ ] Chaos Theory - Replace the effect of an item or trick being played with a completely random effect.
- [ ] CardView
    - [ ] Position & Arc
    - [ ] Hover
    - [ ] Drag
        - [ ] Reposition
        - [ ] Play
    - [ ] Animation

### Items and Inventory
- [ ] Storing items in an inventory
- [ ] Items
    - [ ] Lucky Penny - Flip: Heads -> Double Pot, Tails -> Half Pot
    - [ ] Loaded Dice - Roll a die. Multiply your next bet by the result, with the house covering the difference.
    - [ ] Sticky Fingers - Steal a random item from another player.
    - [ ] Pocket Ace - Replace one of your cards with an Ace of a random suit.
    - [ ] Suspicious Sunglasses - Secretly peek at one random card in each opponent's hand.
    - [ ] Hot Potato - Give this to another player. At the end of each turn, it has a 25% chance to explode, costing its holder half their chips. Otherwise, pass it along.
    - [ ] Communism - Redistribute the pot equally among all remaining players. 
    - [ ] The Ol' Switcheroo - Swap your entire hand with another player's hand.
    - [ ] Marked Card - Change the suit of one card in your hand.
    - [ ] Participation Trophy - If you lose the showdown, receive 25% of the pot as a consolation prize.
    - [ ] Tax Collector - Every opponent must contribute 10% of their remaining chips to the pot.
    - [ ] Banana Peel - The next player to raise accidentally doubles their raise.
    - [ ] Emergency Exit - Fold and recover all the chips you've contributed this round.
    - [ ] Mirror Mirror - Copy the effect of the last item played.
    - [ ] Amnesia Pills - Everyone discards their hand and draws a new one. All bets remain.
    - [ ] Counterfeit Cash - Make your next call for free. If caught by a coin flip, pay double instead.
    - [ ] Rubber Duck - Negate an item targeting you and redirect it toward a random opponent.
    - [ ] Double or Nothing - If you win this round, double your winnings. If you lose, lose an additional amount equal to your total bet.
    - [ ] Divine Intervention - All cards of a randomly selected rank become wild for the remainder of the round.
- [ ] Shop - At the end of each round, players can spend some of their cash on items or "trick" cards in the shop. The shop is instanced.

### Game System
- [ ] Turn System
- [ ] Board State
- [ ] View other peoples hands. (Can only see revealed cards or "back of card")
- [ ] NPC

### Menu System
- [ ] Main Menu
- [ ] Pause Menu
- [ ] New Game
    - [ ] Multiplayer Setup