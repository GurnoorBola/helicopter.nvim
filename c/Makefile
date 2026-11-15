.PHONY: all clean 

BUILDDIR := bin/
SANDBOX := $(BUILDDIR)spawn_sandboxed_agent


all: sandbox

sandbox: $(SANDBOX)

$(SANDBOX): spawn_sandboxed_agent.c
	$(CC) -o $@ $^

clean:
	rm -f *.o $(SANDBOX)
