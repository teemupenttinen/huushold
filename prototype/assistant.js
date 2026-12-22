// Local examples for the prototype. Nothing leaves the browser.
window.HuusholdAssistant = (() => {
  const weekdays = 'sun mon tue wed thu fri sat'.split(' ');
  const months = 'jan feb mar apr may jun jul aug sep oct nov dec'.split(' ');
  const iso = date => date.toISOString().slice(0, 10);
  const index = (list, word) => list.indexOf(word.slice(0, 3).toLowerCase());

  // Use UTC for arithmetic on the board's calendar date, independent of DST.
  function readDate(text, today) {
    const date = new Date(today + 'T12:00:00Z');
    const undated = { text, due: '' };
    const relative = text.match(/\b(?:today|tonight|tomorrow|next week|in (\d{1,3}) (days?|weeks?))\b/i);
    const weekday = text.match(/\b(?:this |next )?(sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)\b/i);
    const exact = text.match(/\b(\d{4})-(\d{2})-(\d{2})\b/);
    const match = relative || weekday || exact || text.match(/\b(?:(\d{1,2})(?:st|nd|rd|th)? (?:of )?)?(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b(?: (\d{1,2})(?:st|nd|rd|th)?\b)?(?:,? (\d{4}))?/i);
    if (!match) return undated;
    if (relative) {
      const count = Number(relative[1]) || (/tomorrow|next/i.test(relative[0]) ? 1 : 0);
      date.setUTCDate(date.getUTCDate() + count * (/week/i.test(relative[0]) ? 7 : 1));
    } else if (weekday) {
      const days = (index(weekdays, weekday[1]) - date.getUTCDay() + 7) % 7;
      date.setUTCDate(date.getUTCDate() + (days || (/next/i.test(weekday[0]) ? 7 : 0)));
    } else if (exact) {
      date.setUTCFullYear(+exact[1], +exact[2] - 1, +exact[3]);
      if (iso(date) !== exact[0]) return undated;
    } else {
      const month = index(months, match[2]);
      const day = Number(match[1] || match[3] || 1);
      date.setUTCFullYear(Number(match[4]) || date.getUTCFullYear(), month, day);
      if (!match[4] && iso(date) < today) date.setUTCFullYear(date.getUTCFullYear() + 1, month, day);
      if (date.getUTCMonth() !== month) return undated;
    }
    const before = text.slice(0, match.index).replace(/\b(?:is |due )?(?:by|in|on|for|before|due) $/i, '');
    const after = text.slice(match.index + match[0].length);
    return { text: (before + after).replace(/\s+/g, ' ').trim() || text, due: iso(date) };
  }

  const categories = {
    gifts: /\b(birthdays?|\d+(?:st|nd|rd|th)|gifts?|presents?|party|wedding|anniversary|christmas cards?)\b/i,
    health: /\b(dental|dentist|doctor|clinic|health|check-?up|pharmacy|prescription|vaccin\w*|pediatrician)\b/i,
    car: /\b(car|auto|tires?|tyres?|garage|vehicle|oil change|mot)\b/i,
    kids: /\b(kids?|school|teacher|daycare|kindergarten|preschool|permission slip|class|homework|elsa)\b/i,
    holidays: /\b(holidays?|vacation|travel|flights?|hotel|trip|passport|packing|camping|cabin)\b/i,
  };
  const category = title => Object.keys(categories).find(id => categories[id].test(title)) || 'home';

  function suggestion(title, area) {
    if (/birthday|\d+(st|nd|rd|th)\b|\bparty\b/i.test(title)) return {
      load: 'L',
      steps: ['Agree on a date and budget', 'Check who can come', 'Book a table', 'Choose a shared gift'],
      message: 'We’re planning a birthday celebration. Which dates would work for you? Would you like to go in on a gift together?',
    };
    if (/\bt[iy]res?\b/i.test(title)) return {
      load: 'M',
      steps: ['Check tire size and condition', 'Ask the tire shop about availability', 'Book a time for the swap'],
      message: 'Could we book a tire change for our car? Please let me know your next available times and the price, including storage.',
    };
    if (/insurance/i.test(title)) return {
      load: 'M',
      steps: ['Find the renewal date', 'Compare coverage and deductibles', 'Confirm the new policy'],
      message: 'Could you send me a renewal quote with the updated premium, deductible and any changes to our coverage?',
    };
    if (area === 'kids' && /meeting|daycare|conference/i.test(title)) return {
      steps: ['Check when we’re both free', 'Ask the teacher for available times', 'Add the meeting to our calendar'],
      message: 'We’d like to book a parent meeting. Could you share a few available times over the next two weeks? We’ll check our calendars and confirm a slot.',
    };
    if (area === 'health' && /appointment|dentist|doctor|check-?up|clinic/i.test(title)) return {
      steps: ['Check available appointments', 'Book a suitable time', 'Save the confirmation and address'],
      message: `Could I book ${/dentist|dental/i.test(title) ? 'a dental check-up' : 'an appointment'}${/elsa/i.test(title) ? ' for Elsa' : ''}? Which times are available in the next two weeks?`,
    };
    if (area === 'car') return {
      load: 'M',
      steps: ['Check the last service report', 'Compare available slots', 'Confirm the booking and price'],
      message: 'We’d like to book our car in. Could you send a quote and a couple of available times?',
    };
    if (area === 'holidays') return {
      load: 'L',
      steps: ['Agree on dates and a budget', 'Compare travel and accommodation options', 'Confirm bookings', 'Make a packing list'],
      message: 'Can we compare dates and agree on a budget for the trip? I can put together a couple of options once we know what works.',
    };
    if (area === 'gifts') return {
      steps: ['Agree on a budget', 'Pick a gift', 'Check delivery time and order'],
      message: 'Would you like to go in on a gift together? Let me know if you have any ideas or a budget in mind.',
    };
    if (/\b(fix|repair|replace|service|broken|leak\w*)\b/i.test(title)) return {
      load: 'M',
      steps: ['Take a photo and note the model', 'Ask for a quote', 'Arrange a time for the repair'],
      message: `I’m looking for help with “${title}”. Could you share a cost estimate and your earliest availability? I can send photos if helpful.`,
    };
    return {
      steps: ['Check what we already have', 'Gather anything still needed', 'Set aside time to finish together'],
      message: `Could we find a time this week to sort out “${title}” together? Let me know what works for you.`,
    };
  }

  function parse(text, areas, todayISO = iso(new Date())) {
    if (!areas.length) return [];
    // Keep “bread and milk” together, split “buy bread and call the dentist”.
    const commands = text
      .replace(/^\s*\d+[.)]\s+/gm, '')
      .split(/(?:[\n;!?]+|\.(?=\s|$)|,(?!\s*\d{4}\b)|\s+\b(?:and|plus)\s+(?=(?:we|i|the|buy|book|get|take|pick|call|plan|make|fix|check|order|pay|send|renew|schedule|clean|email|arrange|find|organize|ask|drop|replace)\b))\s*/i)
      .map(command => command.trim()
        .replace(/^[-*•]\s*/, '')
        .replace(/^(?:and |plus )?(?:please |remind me to |(?:we|i) (?:should|must|need to|have to) )?/i, '')
        .replace(/^(?:we|i) (?:never|haven[’']t) booked /i, 'Book '))
      .filter(command => /[\p{L}\p{N}]/u.test(command));
    return commands.map(command => {
      const result = readDate(command, todayISO);
      const cleaned = result.text
        .replace(/^((?:my )?[^ ]+[’']s \d+(?:st|nd|rd|th))$/i, 'Plan $1 birthday')
        .replace(/^(?:the |our )?car needs (.+t[iy]res?)$/i, 'Swap to $1')
        .replace(/^book the daycare/i, 'Book daycare');
      const title = cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
      const id = category(title);
      const area = areas.find(a => a.id === id) || areas.find(a => a.id === 'home') || areas[0];
      const { load = 'S', steps } = suggestion(title, id);
      return { title, area: area.id, load, due: result.due, subs: load === 'L' ? steps : [] };
    });
  }

  function forTask(task, areaName) {
    const inferred = category(task.title);
    return suggestion(task.title, inferred === 'home' ? category(areaName) : inferred);
  }

  return {
    parse,
    steps: (task, areaName) => forTask(task, areaName).steps,
    draft: (task, areaName, name) => `Hi,\n\n${forTask(task, areaName).message}\n\nThanks,\n${name}`,
  };
})();
