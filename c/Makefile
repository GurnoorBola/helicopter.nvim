.PHONY: all clean

all: spawn_sandboxed_agent

spawn_sandboxed_agent: spawn_sandboxed_agent.c
	$(CC) -o $@ $^

clean:
	rm -f *.o spawn_sandboxed_agent
