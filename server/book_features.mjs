const positive = (value, max = 999_999_999_999) =>
  Number.isSafeInteger(value) && value >= 1 && value <= max;
const idPattern = '[A-Za-z0-9_=-]{8,48}';
const fields = (value, keys) => value && typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));

export function validateBookFeatures(rows, jars, events, require) {
  const categories = new Set();
  const categoryRefs = [];
  for (const row of rows) {
    require(typeof row.value === 'string' && row.value.length <= 12000);
    let value;
    try { value = JSON.parse(row.value); } catch { require(false); }
    let match;
    if ((match = new RegExp('^category\\.(' + idPattern + ')$').exec(row.name))) {
      require(typeof value === 'string' && value.trim() === value && value.length > 0 && [...value].length <= 64);
      categories.add(match[1]);
    } else if ((match = new RegExp('^limit\\.\\d{4}-(?:0[1-9]|1[0-2])\\.(' + idPattern + ')$').exec(row.name))) {
      categoryRefs.push(match[1]);
      require(positive(value));
    } else if ((match = /^expense\.([a-f0-9]{32})$/.exec(row.name))) {
      require(events.get(match[1])?.type === 'SPEND' && typeof value === 'string');
      categoryRefs.push(value);
    } else if (row.name === 'split') {
      require(Array.isArray(value) && value.length <= 20);
      const targets = new Set();
      let share = 0;
      for (const item of value) {
        require(fields(item, ['jarId', 'amount', 'percent']) && jars.has(item.jarId) &&
          !targets.has(item.jarId) && ((item.amount === 0 && positive(item.percent, 100)) ||
          (item.percent === 0 && positive(item.amount))));
        targets.add(item.jarId);
        share += item.percent;
      }
      require(share <= 100);
    } else if (row.name === 'roundup') {
      require(fields(value, ['jarId', 'unit']) && jars.has(value.jarId) && [1000, 5000, 10000, 50000].includes(value.unit));
    } else if ((match = /^periodic\.([1-9]\d*)$/.exec(row.name))) {
      require(jars.has(Number(match[1])) && fields(value, ['amount', 'cadence', 'day', 'starts', 'automatic']) &&
        positive(value.amount) && ((value.cadence === 'week' && positive(value.day, 7)) ||
        (value.cadence === 'month' && positive(value.day, 31))) &&
        typeof value.starts === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value.starts) &&
        typeof value.automatic === 'boolean');
    } else {
      require(false);
    }
  }
  require(categoryRefs.every((id) => categories.has(id)));
}
