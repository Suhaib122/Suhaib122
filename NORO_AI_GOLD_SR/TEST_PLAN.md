# Verification plan

1. Compile the EA in MetaEditor; resolve every error and warning.
2. Verify pivot confirmation uses only closed candles.
3. Check merged-zone stability, score reproducibility, invalidation and drawing.
4. Verify HOLD on conflicting or weak signals.
5. Test BUY/SELL entries, SL/TP placement and broker stop-distance rules.
6. Test risk sizing against tick size/value, volume step and minimum lot.
7. Test spread, daily loss, equity drawdown and position-count guards.
8. Backtest XAUUSD M5 using real ticks where available, commissions and realistic spread/slippage.
9. Use chronological out-of-sample data and walk-forward validation; do not tune on the final test interval.
10. Demo forward test before considering any live deployment.

Report net profit, profit factor, expectancy, maximum drawdown, win rate, number of trades, average win/loss, and robustness to spread/slippage.
