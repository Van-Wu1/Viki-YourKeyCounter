// Statistics use the local wall clock, including on daylight-saving transitions.
const VikiCalendar = (() => {
  function id(date) {
    return String(date.getFullYear()) + String(date.getMonth() + 1).padStart(2, '0') +
      String(date.getDate()).padStart(2, '0');
  }

  function statsDay(now = new Date()) {
    return id(new Date(now.getFullYear(), now.getMonth(), now.getDate() - (now.getHours() < 4 ? 1 : 0)));
  }

  function rangeIds(days, range, end = statsDay()) {
    const date = new Date(+end.slice(0, 4), +end.slice(4, 6) - 1, +end.slice(6));
    let start = end;
    if (range === 'week') {
      date.setDate(date.getDate() - (date.getDay() + 6) % 7);
      start = id(date);
    } else if (range === 'month') start = end.slice(0, 6) + '01';
    else if (range === 'year') start = end.slice(0, 4) + '0101';
    else if (range !== 'day') start = '';
    return days.filter(day => day >= start && day <= end);
  }

  return { statsDay, rangeIds };
})();
if (typeof module !== 'undefined') module.exports = VikiCalendar;
