import { Card } from '../rules/cards.js';
import { HandValue, HandCategory, evaluateHand } from '../rules/evaluate.js';
import { ActionType, GameAction, TableView } from '../game/table.js';

/**
 * Bot decision making. The bot receives ONLY:
 *  - its own three cards (from its own seat), and
 *  - the public table view (no other player's hidden cards).
 * Randomness is injected so decisions can be tested.
 */
export interface BotContext {
  readonly ownCards: readonly Card[];
  readonly seen: boolean;
  readonly chips: number;
  readonly view: TableView;
  readonly mySeat: number;
  readonly random: () => number; // [0, 1)
}

/** Hand strength in [0, 1]. Category dominates; the top rank breaks ties within a category. */
export function handStrength(hand: HandValue): number {
  const categoryScore = (hand.category - 1) / 5;      // 0 .. 1
  const topRank = (hand.tiebreak[0] - 2) / 12;         // 0 .. 1
  return Math.min(1, categoryScore * 0.8 + topRank * 0.2);
}

export function chooseBotAction(ctx: BotContext): GameAction {
  const hand = evaluateHand(ctx.ownCards);
  const strength = handStrength(hand);
  const { view } = ctx;
  const stake = view.stake;
  const maxStake = view.maxStake;
  const allowed = new Set<ActionType>(view.allowedActions);
  const costOf = (amount: number) => (ctx.seen ? amount * 2 : amount);
  const canAfford = (amount: number) => ctx.chips >= costOf(amount);
  const roll = ctx.random();

  // Unseen players who hold a middling-or-better hand often look first to play informed.
  if (allowed.has('seen') && !ctx.seen && strength >= 0.35 && roll < 0.6) {
    return { type: 'seen' };
  }

  // Weak seen hand facing a large stake: fold, unless it is cheap to see it through.
  const expensive = stake >= view.boot * 8;
  if (ctx.seen && strength < 0.2 && expensive && roll < 0.7 && allowed.has('pack')) {
    return { type: 'pack' };
  }

  // Strong hand: sometimes raise, sometimes show when heads-up.
  if (strength >= 0.7 && allowed.has('raise') && stake < maxStake && roll < 0.35) {
    const raiseTo = Math.min(maxStake, stake + view.boot * 2);
    if (raiseTo > stake && canAfford(raiseTo)) return { type: 'raise', amount: raiseTo };
  }
  if (strength >= 0.6 && allowed.has('show') && canAfford(stake) && roll < 0.4) {
    return { type: 'show' };
  }

  // Medium-weak hand with the chips to keep going but no strong reason to continue.
  if (strength < 0.15 && allowed.has('pack') && roll < 0.25) {
    return { type: 'pack' };
  }

  if (allowed.has('chaal') && canAfford(stake)) return { type: 'chaal' };
  if (allowed.has('pack')) return { type: 'pack' };
  // Fallback: cannot call (insufficient chips). Packing is the only legal exit.
  return { type: 'pack' };
}
